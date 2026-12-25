# Sonus 1.7 Audio Lab — Implementation Plan

Phase 0 deliverable, updated with the owner's Phase 0 decisions (2026-12-13, §0). **Only ticket
F0-1 is authorised for implementation.** Every other ticket needs its own authorisation.
Branch `app-update-1.7-audio-lab`; it starts at `0190dd9` (origin/main = Sonus 1.6).

Companion reports, all in this folder:
- `SONUS_1_7_AUDIO_ARCHITECTURE_AUDIT.md` (current engine, with evidence)
- `SONUS_1_7_FUSION_FEASIBILITY.md` (options, recommended engine, analysis)
- `SONUS_1_7_LYRICS_AND_STUDIO_GAP_AUDIT.md` (lyrics, Studio, Song Highlights, settings, navigation)

---

## 0. Phase 0 decisions (owner, 2026-12-13)

| # | Decision | Status | Effect on this plan |
|---|---|---|---|
| D1 | **Settings leaves the bottom dock and becomes a header action.** Header order: **Search → Audio Lab → Imports → Settings**. The dock keeps its other six destinations (home, hot100, insights, tracks, library, playlists). Audio Lab opens its own creative workspace and is never a dock destination. Settings → Audio & Playback is the permanent home of every automatic playback control (Fusion, crossfade, gapless, silence trimming, loudness normalisation, EQ). The Full Player gets a shortcut to that same page. | **Approved** as a requirement; not part of F0-1 | Ticket N1 (§6) implements it. `AppDestination.settings` stays in the enum, because enum names are permanent page-storage keys; it is removed from the dock lists only |
| D2 | **User-facing names:** **Song Highlights** (saved song sections, timestamps, notes, favourite passages); **Audio Edits** (custom trimmed or modified versions of a recording); **Sonus Moments** stays reserved for the existing editorial and chart storytelling system. Internal names stay `song_marks` and `audio_edits`. | **Approved** | "Song Moments" and "marks" in UI text become "Song Highlights"; "versions" becomes "Audio Edits" |
| D3 | Listening accounting: the goals of R1–R9 are approved; the rules are **not**. | **Revision requested** | §4 is rewritten as a revised proposal (A1–A11) with options and trade-offs. No analytics change is authorised. Thresholds are unchanged |
| D4 | The native two-deck Media3 architecture with a shared mixer is approved **for technical investigation and prototyping only**, not production integration. The F2 prototype must demonstrate feasibility before production adoption is authorised. `JustAudioPlaybackEngine` is not replaced in F0-1, and stays as the fallback. | **Conditionally approved** | F3 onward needs a separate go-ahead after F2 evidence |
| D5 | Online lyrics stays a desired capability. Provider licensing, storage, caching, attribution and privacy are investigated later, in an independent task. No network lyrics retrieval, and no assumption that public API access grants a right to store or redistribute lyrics. | **Deferred to research** | L7 becomes a research task (L7-R) before any implementation |
| D6 | Analysis starts with the **current and upcoming tracks only**. No full-library scanning and no charging or idle batch analysis yet; performance measurements are reviewed first. | **Decided** | F1-2 scope fixed; batch analysis is not planned |
| D7 | No external time-stretching library for now. First establish reliable automatic transitions, and beat-aligned mixing where tempos are already compatible. | **Deferred** | Unchanged: `beatMix` only at matching tempos |
| D8 | `lyrics-restore-wip` (68b2698) is preserved untouched (no merge, rebase, rewrite or delete). The lyrics cloud upload gate stays unchanged. Separate review. | **Decided** | Outside 1.7 scope |

### 0.1 Fusion vision (owner amendment)

**Sonus Fusion must not become an ordinary crossfade with a more elaborate name.** The goal is
intelligent, automatic, DJ-style mixing that makes transitions feel musically intentional. In
time, Fusion analyses musical structure (intros, outros, tempo, beats, phrases, energy and
transition compatibility) and chooses its own strategy.

Delivery may be incremental:
1. **Fusion v1:** reliable, automatic, analysis-driven transitions (F5).
2. **Fusion musical intelligence:** beat-aware and phrase-aware mixing, advanced EQ transitions
   and other suitable enhancements (F6).
3. **Later research:** time-stretching, harmonic compatibility and more advanced techniques.

Binding conditions for the 1.7 cycle:
- Fusion's musical-analysis work (F6) **is implemented and listening-evaluated in 1.7**. It is not
  an optional cut. Only its *enablement* depends on quality.
- The full Fusion vision is never declared achieved because crossfades work.
- Experimental features stay off by default unless they meet §9. If they fail, the limitation is
  reported plainly; poor transitions are never shipped.
- Continuous albums, intentional silence and artistic endings are always preserved.

**Planning amendment (F0-2, 2026-12-13).** Fusion is an exceptionally intelligent automatic
mixing system, not a crossfade. Its pipeline is **Analyze → Generate Candidates → Evaluate →
Select → Execute**, with conservative fallbacks and high-confidence selection. The central
experience: *"Turn on Fusion. Press Play. Sonus handles the rest."*

The future investigation list is in the Fusion feasibility report §9:
- phrase and structure;
- beat grid and downbeats;
- vocal overlap;
- harmonic compatibility;
- energy and emotional progression;
- candidate evaluation;
- optional local preference learning.

This amendment is planning only. Candidates, beat matching, harmony, ML and scoring are not
implemented and each needs its own authorisation.

---

## 1. Recommended architecture

1. **Native two-deck mix engine (Feasibility §4, option C2).** Per D4, approved for investigation
   and prototyping (F2) only; production adoption needs a separate decision on F2 evidence.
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
   - Per D6, only the current and upcoming tracks are analysed; there is no library-wide or
     batch analysis.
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
| **Proven-class** (well-understood techniques) | Native engine parity, gapless, conventional crossfade, silence trimming, loudness normalisation, limiter, Fusion v1 (cut / fade / blend from silence, loudness and energy), continuous-album protection, personalities, Studio trims and fades (Audio Edits), Song Highlights, lyrics offset, editing, import and export | Passes its tests, device QA and the §9 listening criteria |
| **Experimental** (implemented and listening-evaluated in 1.7, per §0.1; enabled only when it passes the bar) | Beat and downbeat tracking, `beatMix` at matching tempos, EQ bass-swap, vocal-overlap avoidance, phrase-boundary outro trimming | Enabled by default only if §9 acceptance is met; otherwise it stays off, Fusion v1 behaviour applies, and the limitation is reported |
| **Deferred** | Time-stretch tempo matching (D7), key-aware mixing, ML stems, rendered export, Highlight collections, cloud sync of Studio data, online lyrics (research first, D5), word-level lyrics, a manual pair editor (until Fusion v1 is accepted), library-wide or batch analysis (D6) | A later release or an explicit decision |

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

**v56 `audio_edits`** (portable in backups, local, not synced in 1.7; UI name **Audio Edits**, D2)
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

**v56 `song_marks`** (portable, local; UI name **Song Highlights**, D2; no `moment` substring anywhere)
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
- `PlaybackTransitionCause` gains a cause for automatic planned transitions. How analytics records
  it is **not** decided; see the revised proposal in §4. A handoff is not assumed to be a natural
  completion.
- `PlaybackState` keeps one logical track. An optional `transition` field (kind, progress)
  exists for UI only.

## 4. Listening accounting during Fusion (D3: revised proposal, NOT approved)

**Status.** The owner approved the *goals* of the Phase 0 rules R1–R9, but not the rules. This
section replaces them with a revised proposal for review. **Nothing here is implemented, and no
analytics change is authorised.** The qualification thresholds stay as they are: 30 s, or the
short-track rule (`listening_qualification_policy.dart:6-7`). Changing them would need a
separate decision.

### 4.1 Quantities kept distinct

| Term | Meaning |
|---|---|
| **Audible time** (per track) | Wall-clock time while that track's deck contributes sound to the output (deck gain above −60 dBFS, reported by the engine). During an overlap, two tracks are audible at once |
| **Credited time** | The time that counts toward qualification and listening-time statistics. Across all tracks it sums to wall-clock playing time, never more |
| **Primary track** | The single track shown by Now Playing, the lock screen, Android Auto, lyrics and restoration |
| **Natural completion** | The track's own audio played to its **effective end**: the last non-silent sample of the file, or of the Audio Edit being played |
| **Fusion handoff** | The engine moves the primary track to the next one because a transition plan says so. That is *not* the same as a natural completion. The outgoing track may still finish naturally, faded under the incoming one, or the plan may stop it before its effective end |
| **User skip** | Any user command that leaves the track: Next, Previous, choosing another entry, or a queue edit that removes it |
| **Automatically trimmed silence** | Leading or trailing regions below the silence threshold, removed by a setting. They are never played |
| **Audio Edit playback** | Playing a user-created trim or fade of a recording |
| **Non-counting playback** | Previews, Song Highlight replays (single or looped), editor scrubbing and auditioning, pair-transition previews, and debug harnesses |

### 4.2 How overlapping audio could be represented

| Option | Description | For | Against |
|---|---|---|---|
| O1 Midpoint handoff (Phase 0 R1) | Primary and credit flip at the overlap midpoint; the handoff counts as completion | Simple; one session | The midpoint is arbitrary for asymmetric curves; it **equates a handoff with completion** (rejected) |
| O2 Two concurrent sessions | Both tracks hold open sessions during the overlap; each is credited with its full audible time | Reflects audibility | Credited time exceeds wall-clock time by the overlap, so listening totals double-count. The tracker allows one active session (`listening_session_tracker.dart:164-168`). Pulse, monthly and history totals assume sessions never overlap |
| O3 **Dominance credit** (recommended) | At every instant exactly one track is credited: the one with the larger power share in the mix. Credit and the primary track flip together at the plan's **crossover point C** (where the incoming gain first reaches the outgoing gain, computed from both curves). Audible-but-not-credited time is recorded only as diagnostics | Sums to wall-clock time; one session at a time; no new overlapping rows; works for asymmetric curves | Each track loses some of its audible overlap from its credit (§4.4) |
| O4 Power-weighted split | Each track is credited with its power share during the overlap | "Fair"; sums to wall-clock time | Needs two concurrent sessions with fractional time; hard to explain; with overlaps of 16 s or less it almost never changes a qualification |

### 4.3 Proposed rules (A1–A11)

| # | Rule |
|---|---|
| A1 | **One credited track at a time.** It is always the primary track. Credit and the primary track flip together at the crossover point C, never at a fixed midpoint. No overlapping session rows are written, so credited time sums to wall-clock playing time. |
| A2 | **Qualification is unchanged and uses credited time only.** The incoming track's audio before C is not credited (at most half the overlap), and neither is the outgoing track's audio after C. This deliberately undercounts slightly; it never inflates. |
| A3 | **A handoff is not a natural completion.** Each session gets a local **ending record** (§4.5) whose `ending_kind` is authoritative: `naturalCompletion`, `fusionHandoff`, `crossfadeHandoff`, `userSkip`, `editEnd`, `stopped`, `interrupted` or `failed`. A handoff whose outgoing deck then plays on to its effective end (faded) is recorded as `fusionHandoff` with `outgoing_reached_effective_end = true`. A handoff that stops it early records the musical content dropped (`dropped_content_ms`). |
| A4 | **The legacy `end_reason` stays in its existing set.** A new value would fail the `playback_sessions` CHECK (`analytics_schema.dart:39-42`) and crash older clients' reader (`playback_session_row_mapper.dart:25-29`, `firstWhere` with no `orElse`) when sessions sync. A handoff is written as `completed` purely for compatibility: it is the only existing value meaning "ended without a user command", and it keeps Continue Listening (`continue_listening_service.dart:30-40`) and skip counts behaving sensibly. Every consumer that must tell natural completion from a handoff (completion metrics, history labels) reads `ending_kind`. **Trade-off:** on other devices, and in cloud copies, which have no ending records in 1.7, a handoff looks like `completed`. The alternative is a new `end_reason` value through a table rebuild plus a cloud capability; it is deferred because of that compatibility cost. |
| A5 | **User skips stay skips.** Any user command ends the credited session with `end_reason = skipped` and `ending_kind = userSkip`, as today, including during an overlap before C. After C the incoming track is primary, so Next skips the incoming track. Either way both decks are released according to the user's target. (What Next does mid-overlap is a UX choice; see Q5.) |
| A6 | **Trimmed silence is never credited.** It is never played. Natural completion is judged against the effective end, so trimming trailing silence still gives `naturalCompletion`. The 2 s near-end heuristic (`playback_analytics_controller.dart:357-367`) uses the effective end. Protection rules (continuous albums, intentional silence) turn trimming off, so the full file plays. |
| A7 | **Audio Edits count for the original song.** Credit goes to the edit's `song_id`. The threshold is computed from the **original recording's** duration, so trimming can't lower the bar, and it applies to credited time within the edit. Reaching the edit's chosen end gives `ending_kind = editEnd`, never `naturalCompletion` of the recording. The edit id is stored in the local ending record, not in `playback_sessions`. |
| A8 | **Non-counting playback writes nothing.** Highlight replays (single or looped), editor preview and scrubbing, waveform auditioning, pair-transition preview and debug harnesses create no session, no segment and no qualified play, and add no listening time. The engine tags these states `countingMode: none`, and the analytics controller ignores them. "Play the song from this Highlight" continues as ordinary playback and counts from that point under the normal rules. |
| A9 | **Repeat One** has no self-transition by default; loops count as today. |
| A10 | **History is immutable.** Existing sessions, segments and qualified plays are never rewritten, backfilled or reinterpreted. A session with no ending record keeps its legacy meaning. The cloud `listening_session` payload is unchanged in 1.7. |
| A11 | **Clock.** Credited time is measured as today (wall-clock time while playing). The engine also records each deck's audio-frame counts in the ending record so QA can cross-check credited time against audio time. Moving credit to the audio clock is a separate decision. |

### 4.4 Trade-offs

- **Undercount (A2):** with a Balanced 8 s blend, each song loses about 4 s of audible-but-uncredited
  time. A song heard for 31 s, including the full 8 s blend at its start, might not qualify.
  Accepted, because the alternative risks plays qualifying on faded intros.
- **Coarse `end_reason` (A4):** it keeps old clients and cloud copies safe, at the cost of
  `completed` meaning "ended without a user command" for handoffs; precision lives in the local
  ending record.
- **Edits under 30 s (A7):** under the original-duration threshold they can never qualify. This
  is intended, since a short excerpt isn't a play of the song, but it needs confirming (Q3).
- **Highlights (A8):** looping a Highlight for minutes adds no listening time. This is intentional
  inflation protection.

### 4.5 Proposed local ending record (later ticket; not F0-1)

`playback_session_endings` (new table, local, written once when both decks are released):
`playback_session_id` (PK, FK, cascade), `ending_kind`, `transition_kind` (gapless | cut | fade |
blend | beatMix | crossfade | null), `crossover_at`, `credited_ms`, `audible_ms`,
`incoming_audible_before_credit_ms`, `outgoing_audible_after_credit_ms`, `effective_end_ms`,
`outgoing_reached_effective_end`, `dropped_content_ms`, `trimmed_leading_ms`,
`trimmed_trailing_ms`, `audio_edit_id`, `deck_frames`.

Backup classification is an open question (Q4).

### 4.6 Questions for the owner

- **Q1:** Accept A4 (coarse `end_reason = completed` for handoffs, with the precise kind locally),
  or plan the CHECK rebuild and cloud capability for a dedicated value?
- **Q2:** Accept the A2 undercount?
- **Q3:** Should Audio Edits shorter than 30 s ever be able to qualify?
- **Q4:** Should ending records be included in backups (portable) or kept device-local?
- **Q5:** During an overlap before C, should Next skip the incoming track as well, or complete the
  transition at once?

Reported only, out of scope: `AnalyticsSummary.qualifiedListeningDuration` sums each play's
qualification snapshot (about 30 s) rather than real listening time
(`analytics_summary_service.dart:84-86`).

## 5. Dependencies and technical risks

| Risk | Impact | Mitigation |
|---|---|---|
| Media3 version alignment (just_audio pins 1.4.1) | Build conflicts, duplicate classes | F2 pins Media3 1.4.1, the same artefacts. Retiring just_audio is decided only after F3 parity |
| Native engine parity (gapless, focus, noisy, seek, queue, shuffle, repeat, restore, Auto) | Regressions in core playback | F3 runs the entire existing player and analytics regression on a fake of the new engine, then a device parity checklist; the kill switch stays |
| Beat tracking unreliable across genres | Bad-sounding beat mixes | Experimental tier with confidence gates; the downgrade chain never escalates; §9 bar |
| Accounting during overlap | Chart integrity | The rules are not approved (D3); the §4 revised proposal (A1–A11) is under review. Once approved, they are tests first, then a full analytics regression and device QA comparing counts |
| Analysis cost (CPU, heat, battery) | Device experience | Analysis runs just-in-time for the current and upcoming tracks only (D6), on a low-priority thread, and can be cancelled; F0-1 measures decode cost; batch analysis is not planned |
| AudioSink back-pressure or clock bugs | Drift, underruns | F2 PoC measures underruns and timing; fallback to C1 or Oboe is evaluated only if they occur |
| Clipping on overlaps | Distortion | Pre-attenuation from LUFS and true-peak plus a master limiter; §9 metric |
| Naming collisions (Moments, versions) | Guard and grep confusion, user confusion | Decided (D2): UI names Song Highlights and Audio Edits; internal names `song_marks` and `audio_edits`; Sonus Moments stays reserved |
| Header and dock change | Layout and test churn | Decided (D1); changes isolated in ticket N1 |
| Lyrics provider terms and privacy | Legal and trust | D5: research task L7-R first; local lyrics work proceeds without it |

**New dependencies, needing approval in their own tickets:**
- direct `androidx.media3:media3-exoplayer` (already present transitively);
- nothing else is planned for v1.

A time-stretch library (Signalsmith Stretch, MIT) is deferred to its own decision.

## 6. Phases and tickets

Every ticket is independently testable, has its own targeted tests, and gets a local commit.
The full suite runs only at phase close-out (risk-based regression policy).

### Phase F0 — Measurement foundation (no user-visible change)
- **F0-1 Native decode channel and measurement harness** (first ticket, §13). **Authorised 2026-12-13.**
- **F0-2 Analysis core v1 in a Dart isolate.** Silence, BS.1770 loudness and true peak, energy
  curve, peaks. **Authorised and implemented 2026-12-13 (§14); device measurement pending.** Tests use synthetic signals: generated tones, noise, silence gaps and click
  tracks at known BPM, so no copyrighted fixtures are committed.

### Phase F1 — Analysis cache
- **F1-1 Schema v55 `audio_analysis`**, with DAO, backup classification (deviceLocal) and
  migration tests.
- **F1-2 `TrackAnalysisService`.** Just-in-time analysis of the current and upcoming tracks only
  (D6: no library scan, no charging or idle batch), cancellation, failure records and version
  invalidation.

### Phase F2 — Two-track mixing proof of concept (debug only; D4: investigation and prototyping)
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
- Device parity QA follows. **This is the go/no-go gate for the native engine.** Under D4, F3 itself
  needs a separate production-adoption decision based on F2 evidence.

### Phase F4 — Proven audio settings
- **F4-1 Audio & Playback settings model and page.**
  - Fields added additively; Settings tile renamed.
  - The guard test is revised per control.
  - Full Player menu shortcut "Audio & Playback" pushes the same page.
- **F4-2 Conventional crossfade** (when Fusion is off) and **gapless** toggle. Needs the D3
  accounting rules approved first (§4: A1, A2, A4, A5, A11 and the ending record).
- **F4-3 Silence trimming** (leading and trailing), with A6 once approved.
- **F4-4 Loudness normalisation** (track and album) and the limiter.
- **F4-5 EQ presets**, only if mixer EQ passes F2-2 quality checks.

### Phase F5 — Fusion v1 (proven-class)
- **F5-1 `FusionPlanner` v1.** Kinds: gapless, cut, fade, blend. Uses silence, loudness and
  energy; personalities; guards; downgrade chain.
- **F5-2 Continuous-album and intentional-silence protection**, and live-album bounds.
- **F5-3 Mid-transition robustness.** Skip, seek, queue edit, shuffle toggle, pause, focus loss,
  Bluetooth drop, app background, Auto.
- **F5-4 Quality evaluation round 1** (§9). Fusion v1 ships only if it passes.

### Phase F6 — Fusion musical intelligence (experimental; implemented and evaluated in 1.7, §0.1)
- **F6-1** Onset envelope and tempo estimation, with confidence.
- **F6-2** Beat-grid tracking (dynamic programming) and its evaluation against labelled click and
  synthetic beats.
- **F6-3** Downbeat and phrase heuristics (4/8/16 bars).
- **F6-4** `beatMix` at matching tempo (within ±2%) with phrase-aligned entry.
- **F6-5** EQ bass-swap during blends and beat mixes.
- **F6-6** Vocal-likelihood heuristic and its overlap guard.
- **F6-7** Quality evaluation round 2. Each experimental feature is enabled only if it passes; any
  that fails is reported with its measured limitation and stays off.

### Track S — Sound Studio, Song Highlights and Audio Edits (after F1 for waveform; playback depends on F3)
- **S1** Schema v56 `audio_edits` and `song_marks`, DAOs, merge remap, backup portable
  classification and restore tests.
- **N1** Navigation (D1 approved): header Search → Audio Lab → Imports → Settings; Settings leaves
  the dock, which keeps six destinations; an empty Audio Lab workspace page (not a dock
  destination); updated header, dock, swipe and accessibility tests. The Full Player shortcut to
  Settings → Audio & Playback lands with F4-1.
- **S2** Waveform view from the cached peaks: zoom, playhead and an accessible numeric
  alternative.
- **S3** Song Highlights (`song_marks`): create, name, annotate and list per song; replay in
  non-counting mode (A8); preferred preview.
- **S4** Audio Edits (`audio_edits`): trim and fades with live preview through the mix engine
  (non-counting), saving multiple edits per song, a default edit, and accounting rule A7 once approved.
- **S5** (deferred) Rendered export: MediaCodec AAC plus MediaMuxer to a SAF document.

### Track L — Lyrics (independent; can interleave)
- **L1** Apply the stored `offset_ms` on read, plus tests. This is a defect-class gap.
- **L2** Offset control in the Lyrics page (±50 or 100 ms steps, reset) through `setUserOffset`.
- **L3** Per-song import of .lrc or .txt, and a manual plain or synced editor, through
  `saveUserEdit`.
- **L4** Tap-along synchronisation tool in Audio Lab, with per-line retiming saved as a user edit.
- **L5** Export to .lrc or .txt through the create-document channel.
- **L6** Embedded FLAC, Vorbis and MP4 lyrics reading.
- **L7-R** (D5) Research only: candidate providers, their licensing, storage, caching,
  attribution and privacy terms. No network retrieval is implemented until a later decision.
- **AutoLyrics (AL0–AL7)**: the owner's primary lyrics goal and a **core 1.7 acceptance
  requirement** (R-AL, 2026-12-14; §11 item 6a), not a deferred convenience. Automatic, on-device transcription and synchronisation. It begins with the AL0
  feasibility and performance investigation; nothing is implemented and no dependency is added
  until AL0 reports. See §17. L1–L3 stay as the supporting correction tools.

### Track F8 — Manual pair transition editor (after F5 acceptance; optional for 1.7)

## 7. Integration sequencing

```
F0 ─▶ F1 ─▶ F2 ─▶ F3 (go/no-go) ─▶ F4 ─▶ F5 (ship gate) ─▶ F6 (flagged) ─▶ F8
          └─▶ S1 ─▶ N1 ─▶ S2 ─▶ S3 ─▶ S4 (needs F3)
L1 ─▶ L2 ─▶ L3 ─▶ L4 (needs N1 for workspace) ─▶ L5 ─▶ L6      L7-R (research, D5)
```

**Fusion quality comes first.** F6 is implemented and listening-evaluated in 1.7 (§0.1); only its
enablement depends on quality. If time runs short, cut S5, F8, L4–L6 and S4, in that order, before
compromising F3 parity, F5 quality or the F6 evaluation.

## 8. Regression and device validation

- **Per ticket:** targeted tests only (the risk-based policy).
- **Phase close-outs** for F3, F5 and the release candidate: the full suite at `-j 2`.
- **New automated suites:**
  - accounting rules (§4, once approved), with tracker and controller tests on a simulated mix
    engine;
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
  separation in the playback or Fusion path. (Vocal separation as a pre-processing step for
  AutoLyrics is under investigation in AL0, §17; it is not approved for implementation.)
- No cloud sync of edits, marks or analysis; no Supabase migration in 1.7.
- No online lyrics retrieval (D5: research only); no word-level karaoke. (Word-level timing is
  an advanced AutoLyrics goal, §17; not scheduled.)
- No library-wide or charging/idle batch analysis (D6); no time-stretching library (D7).
- Audio Lab is not added to the bottom dock, and no Audio Lab UI appears in Android Auto.
- No rendered export unless S5 is pulled in explicitly.
- No changes to existing qualification thresholds, historical events, Sonus Moments or chart
  rules. Accounting changes need D3 approval of §4.
- iOS is out of scope; the native engine is Android-only.

## 11. Expected acceptance criteria for 1.7

1. **Native engine.** The parity checklist passes with no regression in gapless, focus, media
   session, Android Auto, restore or accounting. The kill switch works.
2. **Fusion v1.** It meets §9 Layer 1 and Layer 2, with Subtle, Balanced and Bold audibly
   distinct. Enabling Fusion needs no other configuration.
3. **Settings.** Every automatic preference lives only in Settings → Audio & Playback. The Full
   Player shortcut opens the same page, and playback continues uninterrupted on return.
4. **Accounting.** The approved §4 rules are covered by tests. A device QA session shows no
   duplicate or phantom qualified plays across 50 Fusion transitions, 20 skips mid-transition and
   20 Song Highlight replays, and credited time never exceeds wall-clock time.
5. **Studio.** Audio Edits and Song Highlights round-trip through backup and restore, survive duplicate merges,
   never alter files, and never create qualified plays from previews.
6. **Lyrics.** The offset is applied and adjustable; per-song import, editing and export work;
   provenance precedence is respected.
6b. **Car playback (release requirement, owner 2026-12-14; §18.3).**
   - **Must keep working with the native engine, Fusion and the audio enhancements:**
     - Bluetooth car audio;
     - Android Auto controls and browsing;
     - steering-wheel and external media buttons;
     - wired and USB output;
     - focus changes from navigation, calls and assistants;
     - route changes and disconnections.
   - **One logical player:** Android Auto never sees two decks or conflicting states. During a
     Fusion transition, queue navigation, metadata, commands, focus and accounting stay correct.
   - **No driver-facing editing controls.**
6a. **AutoLyrics (core requirement R-AL, owner 2026-12-14; §17).** After an ordinary MP3
   import, with AutoLyrics enabled, a song without lyrics gets synchronised lyrics in the Full
   Player with **no manual preparation**: no finding, typing, importing or timing by the
   listener. Further criteria:
   - Lyrics come from an authorised source when one is available, otherwise from automatic
     transcription and synchronisation.
   - User edits are never replaced.
   - Uncertain lines are withheld or marked, never shown as confident.
   - Instrumentals are not given invented lyrics.
   - Playback is not interrupted.
   - No recording leaves the device without explicit consent.

   Manual tools (L1–L3) are optional fallbacks only. The quality bar (accuracy and timing
   thresholds) is set from the AL0 report.
7. **Navigation.** The header order is Search → Audio Lab → Imports → Settings (per D1). All
   controls are at least 48 dp and pass the 2× text and high-contrast tests.
8. **Fusion vision (§0.1).** F6 musical analysis was implemented and listening-evaluated; each
   experimental capability is either enabled because it met §9 or reported off with its measured
   limitation. The vision is not declared achieved on the strength of crossfades.
9. **Quality gates.** `flutter analyze` is clean; the full suite passes at the RC; device QA
   evidence is archived.

## 12. Owner decisions

All eight Phase 0 decisions were taken on 2026-12-13; see §0. Still open:
- **D3 follow-up:** approval of the revised accounting proposal (§4, questions Q1–Q5). Needed
  before F4-2.
- **D4 follow-up:** production adoption of the native engine, on F2 evidence. Needed before F3.
- **D5 follow-up:** a provider decision after the L7-R research.
- **D6 follow-up:** whether batch analysis is ever needed, after F0-1 and F1 measurements.

## 13. First implementation ticket (authorised 2026-12-13)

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

### 13.1 F0-1 implementation record (2026-12-13)

**1. Completed implementation**
- Android, `android/app/src/main/kotlin/com/sonus/sonus_next/audiodecode/`:
  - `MediaCodecPcmSource`: MediaExtractor + MediaCodec (synchronous mode). It reads absolute
    paths and `file://` URIs directly, and `content://` URIs through
    `ContentResolver.openAssetFileDescriptor`.
  - `PcmConverter`: converts every MediaCodec PCM encoding (8/16/24/32-bit, float) to float.
  - `MonoResampler`: averages channels to mono, then a windowed-sinc filter (Blackman, 16 zero
    crossings, cutoff 0.45 × the lower rate) resamples to a fixed 11,025 or 22,050 Hz.
  - `PcmChunker`: splits output into contiguous float32 chunks of 1,024–88,200 frames
    (default: one second).
  - `AudioDecodeJob`: runs on a 2-thread background pool at background priority. It checks for
    cancellation between decoder buffers and always releases the codec, extractor and file
    descriptor *before* sending exactly one terminal event.
  - Structured error codes: `invalid_argument`, `not_found`, `permission_denied`, `unreadable`,
    `no_audio_track`, `unsupported_format`, `malformed_stream`, `decoder_failure`, `busy` (more
    than two jobs) and `internal`.
  - `AudioDecodeChannel`:
    - MethodChannel `com.sonus.sonus_next/audio_decode` (`start`, `cancel`, `cancelAll`).
    - EventChannel `…/audio_decode/events` (`info`, `chunk`, `completed`, `cancelled`, `failed`).
    - Registered in `MainActivity` next to the existing channels and disposed with the engine.
  - Native statistics per job: input and output frames, elapsed time, process memory at start
    and peak (Java heap + native heap), and cancel latency.
- Dart, `lib/core/audio/decoding/`:
  - The `AudioDecoder` interface and its models.
  - `MethodChannelAudioDecoder`:
    - Assigns job ids itself.
    - Rejects blank, relative and remote sources and unsupported rates before calling native.
    - Re-checks the event contract: info first, then chunks numbered and contiguous, and a
      completed count that matches. A violation fails the job with `protocol` and cancels the
      native side.
    - Cancelling the stream subscription cancels the native job.
  - `AudioDecodeMeasurer`: records codec, rates, chunk count, frames, ordering, Dart wall time,
    time to first chunk, native elapsed time and realtime factor, memory, cancel latency
    (native and round trip), and peak/RMS. It keeps no samples.
- Debug harness, `lib/debug/audio_decode_harness/`:
  - A separate entry point; the app never imports it (enforced by a test).
  - It shows only a notice in release builds.
  - It imports no database, library, playback, listening, lyrics, sync or cloud code (also
    enforced by a test), so it cannot touch library metadata, stream counts, song identities
    or playback state. It only opens sources for reading.
  - Sources: the system picker (SAF `content://` on Android) or a typed absolute path.
  - Each source gets a full decode plus, optionally, a cancellation run at 30 %. Results are
    shown, can be copied as JSON, and are logged as `SONUS_DECODE_MEASUREMENT {json}`.
  - Intended run: the isolated QA install in profile mode,
    `flutter run --flavor qa --profile -t lib/debug/audio_decode_harness/audio_decode_harness_main.dart`.
- Build: `testImplementation("junit:junit:4.13.2")` only; there is no runtime dependency.

**2. Verified behaviour (local, no device)**
- Kotlin JVM unit tests: 41 passed at 4091259; 43 after F0-1-D (`:app:testProdDebugUnitTest`). They cover:
  - `MonoResamplerTest` (11, plus 2 added in F0-1-D: a speed guard and the many-phase path):
    - output length for 6 rate pairs;
    - level and frequency kept for 440 Hz;
    - 8 kHz attenuated below −40 dB at 11,025 Hz;
    - DC preserved;
    - stereo and 3-channel mono conversion;
    - block-size invariance;
    - impulse timing;
    - pass-through;
    - empty input;
    - use after flush.
  - `PcmConverterTest` (7): every encoding; buffer position untouched; partial samples ignored.
  - `PcmChunkerTest` (3) and `AudioSourceRefTest` (5): chunk sizes, indices and start frames;
    file, `file://` and SAF parsing; rejected sources; wire names.
  - `AudioDecodeJobTest` (15):
    - completion order and contiguous chunks;
    - 48 kHz stereo to 22,050 Hz mono;
    - empty source;
    - idle reads, and a stalled decoder;
    - cancel mid-stream, cancel before start, and a cross-thread cancel;
    - every structured open error, a factory error, and a malformed stream midway;
    - an unexpected exception becomes `internal`;
    - a failing close;
    - invalid source info;
    - an HE-AAC-style rate reveal, and a later rate change rejected;
    - exactly one terminal event on every path;
    - the source closed before every terminal event.
- Dart tests: 25 new, all passed.
  - `method_channel_audio_decoder_test` (17), against mocked method and event channels:
    - event order;
    - path and SAF arguments;
    - validation;
    - every native error code, a busy refusal, an unknown code, and a missing plugin;
    - out-of-order, gapped, pre-info and miscounted chunks;
    - cancel, cancel before listening, and subscription cancel;
    - concurrent jobs;
    - the channel released when idle, and a channel error.
  - `audio_decode_measurement_test` (4).
  - `audio_decode_harness_test` (4):
    - the import boundaries (two tests);
    - the release refusal;
    - a widget run.
- Regression checks:
  - `flutter analyze` (whole project): no issues.
  - `flutter test -j 2 test/features/player test/features/analytics test/core/lyrics
    test/core/audio test/debug`: 1,328 passed, 0 failed.
  - `flutter build apk --profile --flavor qa -t …/audio_decode_harness_main.dart` built (it was
    not installed). The prod debug variant compiled as part of the unit-test task.
- The cross-thread cancel test (asserts < 100 ms) is a **JVM** timing with a fake 5 ms-per-buffer source. It is
  not a device measurement.

**3. Experimental capabilities**
- The harness is debug and profile only. The decoder has no production caller yet; F0-2 will
  be the first.
- Encoder delay and padding (MP3/AAC priming) are not compensated. The output starts at the
  decoder's first sample. Absolute alignment at the millisecond level is a later concern
  (F1-1/F3).

**4. Device verification: F0-1-D, 2026-12-13 (measured; report: `SONUS_1_7_F0_1_DEVICE_QA.md`)**
- **Device:** Galaxy S26 Ultra, Android 17. The harness ran in the separate QA install
  (`com.sonus.sonus_next.qa`, profile build). The production app, its data, MediaStore and
  system settings were verified unchanged.
- **Status: F0-1 is ACCEPTED.** All six criteria were met on the device, after one fix:

  | Criterion | Measured (fixed build `f39951b`) |
  |---|---|
  | Formats | MP3 CBR/VBR, AAC, FLAC 16/24-bit and Opus at 44.1/48 kHz all decode. E-AC3-JOC 6-channel also decodes. |
  | Access | File paths (12 sources), MediaStore `content://` (6), and a SAF document chosen in the system picker (1) all work. Without permission, sources fail with `permission_denied`. |
  | Speed (target ≥ 15×) | Minimum 43.1×, median 55.0×, maximum 111.9× over 80 full decodes. |
  | Cancellation (target ≤ 100 ms) | 80 of 80 stopped. Native latency at most 5.6 ms (median 1.1 ms); round trip at most 5.9 ms. |
  | Errors | All 13 error cases are structured codes; there were 0 crashes. |
  | Playback | While decoding during playback: 0 mixer underruns, 0 player interruptions, and the decode stayed at 43–59×. |

- **Defects found and fixed during F0-1-D:**
  - **D-1:** the harness picker decoded cache copies instead of SAF documents (`f767c19`).
  - **D-2:** the resampler held decoding at 14–22× (`f39951b`, polyphase rewrite). Output is
    identical, and a regression test fails on the old code.
- **Device limitations carried forward:**
  - Samsung's FLAC path ends about 0.2 s short.
  - Damaged or truncated files complete without an error, so analysis must compare decoded
    and container durations.
  - Samples can exceed 1.0 (peaks of 1.09).
  - Codec memory in the codec process is not measured.
  - SAF was covered with one document.

**5. Future tickets**
- F0-2: analysis core v1. Implemented 2026-12-13 (§14). It has no production caller yet;
  F1-2 will be the first.
- F0-1 follow-ups from device QA:
  - the FLAC end shortfall: settled by F0-2-D (§14.6). Samsung's own FLAC extractor and
    decoder lose 0–2 trailing frames. Results are reported incomplete, never padded.
  - reporting a decoded-versus-container duration mismatch: done in F0-2 (completeness
    status);
  - compensating for encoder delay: Samsung's decoders trim the priming themselves. Since
    F0-2-D the trace reports the trim (`leadingTrimUs`) and no longer counts it as missing.
- A native ring buffer and an Opus fallback are not needed: EventChannel throughput was not
  the limit, and Opus decodes on the target phone.

---

## 14. F0-2 Audio Analysis Core v1 (record)

Authorised 2026-12-13 after F0-1 was accepted (§13.1, part 4). The full report, with
algorithms, reference values, performance, FLAC findings and open questions, is
`SONUS_1_7_F0_2_ANALYSIS_CORE.md`.

**1. Scope delivered**
- **A reusable, read-only analysis service** (`lib/core/audio/analysis/`) consuming the F0-1
  stream incrementally:
  - leading and trailing silence, with digital and low-level silence kept apart, a relative
    plus absolute threshold, and a 1 s minimum gap;
  - BS.1770-4 integrated loudness, with EBU 3342 loudness range and a momentary curve;
  - sample peak and 4× true peak, both unclamped;
  - a 100 ms energy curve;
  - 10 ms waveform min/max, reducible;
  - decoded-duration validation with documented tolerances and an `incomplete` status.
- **A narrowly scoped native addition.** Reduced mono cannot give BS.1770 loudness or true
  peak, so the opt-in `LevelMeter` K-weights and peak-measures the decoder's full-rate,
  all-channel PCM. It sends 100 ms segments as `levels` events. F0-1 callers are unaffected.
- **Diagnostics:**
  - an end-of-stream trace (input units and timestamps, output buffers, end-of-stream, and
    timestamp gaps);
  - a validated `decoderName` override, for diagnosis only;
  - harness plans with `analyse` and `decoderName`.
- **Structure:** immutable, versioned results (`AudioAnalysis.currentVersion = 1`) that are
  plain data and cacheable. The final computation runs in a background isolate.

**2. Not done (out of scope)**
- No cache table or migration, and no backup or sync change.
- No library scan, and no user-facing workflow.
- No production caller. No change to playback, queue, stats, charts, identities, lyrics,
  settings or navigation.
- No Fusion candidates, beat, harmony, ML or scoring (planning amendment only, §0.1).

**3. Verification**
- **Kotlin:** 67 audiodecode tests pass, 24 of them new. They cover the BS.1770 coefficients,
  the EBU −23 LUFS calibration, the mono −23.01 LUFS equivalent, a pyloudnorm cross-check,
  true-peak accuracy and job levels.
- **Dart:** analysis, protocol and harness tests pass, including:
  - EBU Tech 3341 cases 1–5 and Tech 3342 cases 1–4;
  - exact gating derivations;
  - silence, fade, completeness and pipeline cases.
- **One defect was found and fixed during F0-2:** the decode stream's `onDone` raced the
  background computation and failed good analyses. A regression test fails without the fix.
- **Device measurement:** done in F0-2-D (§14.6).

**4. FLAC shortfall**
- On the phone, whole trailing FLAC frames were omitted: 2 of 2,584 (G1) and 3 of 2,813 (G2).
  The files themselves are complete: STREAMINFO matches an independent decoder.
- The cause is in the platform's FLAC path (extractor or `c2.sec.flac.decoder`). Which one is
  not yet established.
- Detection works, so such results are `incomplete` with trailing silence unknown. No
  correction was made, and samples are never fabricated.
- Settled on the device (§14.6).

**5. Next**
- F1-1 (schema v55 `audio_analysis`). It is not started and needs its own authorisation; the
  status mapping is listed in the report §8.

**6. Device verification (F0-2-D, 2026-12-13)**

On a Galaxy S26 Ultra (Android 17), QA harness only; production Sonus untouched. Full
results are in the report §9.

- **Performance with the full-rate level meter on:**
  - RTF minimum 21.7×, median 28.3× (target ≥ 15×);
  - during playback, minimum 21.4×.
  - The meter is the whole extra cost: about 55 % of decode throughput. Analysis without it
    runs at decode-only speed (median 58.5× against 59.3×).
  - Cancellation: native ≤ 8.8 ms.
  - Thermal status ≤ 1.
- **Playback:** 0 underruns; probe drift 0 ms.
- **Correctness:**
  - EBU 3341 and 3342 cases exact;
  - integrated loudness within 0.01 LU of the independent references;
  - true peak within −0.06 dB, except the known high-frequency under-read (−0.22 dB on G1);
  - identical results at 11,025 and 22,050 Hz.
- **FLAC:** Samsung's `SFLACExtractor` sends unframed chunks with zero timestamps, and
  `c2.sec.flac.decoder` drops 0–2 tail frames.
  - AOSP's decoder is worse, at 2–52 % lost.
  - No in-scope fix exists. Results stay `incomplete`.
- **Defect fixed (`aeb5ef5`):** decoder priming trims were counted as timestamp gaps. That
  made 10 of 12 MP3 and E-AC-3 analyses falsely `incomplete`. The regression test fails
  without the fix, and the device re-measurement confirms it.
- **Remaining limitations:**
  - Samsung FLAC tail loss;
  - the true-peak high-frequency under-read;
  - mono-based silence (antiphase stereo reads as silent);
  - platform clipping of float overs;
  - the meter's cost.
- **Result:** every documented acceptance criterion is met.
- **F0-2 ACCEPTED by the owner (2026-12-13),** with the limitations above. F1-1 authorised
  the same day (§15).

---

## 15. F1-1 Audio Analysis Cache Persistence (record)

Authorised 2026-12-13 after F0-2 was accepted. Persistence, cache correctness and integration
contracts only. Nothing schedules analysis, and nothing user-facing changes, apart from one
proposed disclosure line in Data & Privacy (point 6).

**1. Schema v55: `audio_analysis`**
- Migration 54 → 55 creates one new, empty, device-local table and its index
  (`idx_audio_analysis_version`), in `AudioAnalysisSchema`. No existing row or table is
  touched. There is no downgrade: `install-device.ps1` refuses downgrades.
- **Columns, as built:**
  - `audio_signature` (primary key);
  - `audio_full_hash`;
  - `analysis_version`;
  - `status` (`complete|partial|failed`);
  - `mime`, `decoder_name`, `sample_rate`, `channels`, `analysis_sample_rate`;
  - `declared_duration_ms`, `decoded_duration_ms`, `missing_ms`;
  - `leading_silence_ms`, `trailing_silence_ms`, `silence_trusted`;
  - `integrated_lufs`, `loudness_range_lu`, `sample_peak_dbfs`, `true_peak_dbtp`;
  - curve blobs: `energy_curve`, `loudness_curve`, `waveform_peaks`;
  - reserved, NULL until a later ticket writes them: `tempo_bpm`, `tempo_confidence`,
    `beat_grid`, `downbeat_offsets`, `phrase_boundaries`, `vocal_likelihood`;
  - `limitations` and `reliability_flags` (sorted, comma-separated keys);
  - `diagnostics_json` (completeness and trace);
  - `failure_code`, `failure_message`;
  - `analysed_at`.
- **What the CHECKs make impossible to store:**
  - a failed row holding any measurement, or lacking a failure code;
  - a complete row without its decoded duration and both silence boundaries;
  - trusted silence on anything but a complete row;
  - negative times, and out-of-range values.
- **Unknown is never zero.** Every measurement is NULL when unknown. Times are whole
  milliseconds rounded down, so a cached boundary never claims more silence than was measured.
  Missing audio is rounded up.

**2. Identity and invalidation** (`AudioContentIdentity`)
- **The key** is the existing `media_file_bindings.audio_signature` (BUG-09). It is not a new
  fingerprint, and the song identity system is untouched.
- **Retagging, renaming and moving** keep the signature, so they keep the cached result.
  Identical copies share one row.
- **A changed recording** has another signature, so the lookup misses.
- **The sampled signature has a limit:** it hashes the length plus the first and last 64 KiB.
  Safeguards:
  1. The binding's full SHA-256 is stored when known. A lookup whose known full hash differs
     returns stale.
  2. `AudioContentIdentity.fromBinding` refuses a binding whose file size or modification
     time changed since its scan. A changed file is never looked up, or stored, under its old
     identity.
  3. The signature string carries its rules version (`v1:`). A row is only used while
     `signature_version` matches the current rules.
- **Algorithm versions:** a row made by another `AudioAnalysis.currentVersion` is returned
  `stale` with no values. `removeOtherVersions` clears such rows.
- **Retry:** partial and failed rows are `retryable`. `removeRetryable` (all rows, or one
  signature) and `remove` make the next lookup miss.
- **Known gap: only MP3 files have a signature today**
  (`AudioIdentityReader`/`Mp3AudioRegionLocator`). So FLAC, M4A, AAC and Opus recordings
  cannot be cached, and F1-2 must analyse them without a cache. Extending the identity rules
  to other containers would change the import identity system. That is a separate,
  owner-gated decision. F1-1 does not invent a second key.

**3. Complete, partial and failed** (`CachedAnalysisMapper`)
- **F0-2 `complete`** becomes cached `complete` only when every required measurement is known
  and trustworthy.
  - It becomes `partial` when any of these hold:
    - the decode was incomplete, which covers the Samsung FLAC tail;
    - timestamp gaps;
    - no end-of-stream;
    - unknown trailing silence;
    - an unverifiable duration;
    - no levels;
    - suspected mono cancellation.
  - Partial rows keep their trustworthy values (loudness, peaks, curves) and their
    diagnostics. They are never `silence_trusted`, so no later feature may trim from them.
- **Mono cancellation is suspected** when the mono stream is entirely silent but loudness is
  measured, or when the mono peak is more than 20 dB below the full-resolution sample peak.
  F0-2-D Q3, antiphase stereo, is the case this catches.
- **Failed** rows are stored only for failures about the content itself:
  - `unreadable`, `no_audio_track`, `unsupported_format`, `malformed_stream`,
    `decoder_failure`;
  - they keep no measurement, and the message is capped at 500 characters.
- **Never stored:**
  - cancelled results;
  - results from another algorithm version;
  - failures about the device or the moment: `not_found`, `permission_denied`, `busy`,
    `invalid_argument`, `protocol`, `internal`, `analysis_error`.
  - So a missing or unavailable recording never creates a result, and never replaces an
    earlier good one.

**4. Repository** (`SqliteAnalysisCacheRepository`, the only authority for cached analysis)
- **API:** `lookup`, `store`, `remove`, `removeRetryable` and `removeOtherVersions`.
  - `lookup` returns one of: hit (current version, agreeing content, readable), miss, or
    stale (other version, different content, or unreadable). A stale result carries no
    values, so nothing incompatible can be taken for current.
- **Writes** are single transactions through `AppDatabase.transaction`, so they wait for a
  restore.
- **Store replaces** the row for the same audio (one row per signature).
- **Reads re-check the schema's invariants.** Any malformed value (an unknown status or flag,
  a bad blob, the wrong type) makes the row unreadable, and it is reported as stale, never
  guessed at.

**5. Curve encoding** (`AnalysisCurveCodec`; deterministic and little-endian)
- **Level curves** (energy dBFS, momentary LUFS):
  - the magic `SL`, format 1, a kind byte, a u16 points-per-second and a u32 count;
  - then an i16 per point in hundredths of a dB, with −32768 meaning no value;
  - values are rounded to 0.01 dB and clamped to ±327.67.
- **Waveform:**
  - the magic `SW`, format 1, a reserved 0, a u32 bucket duration in µs and a u32 count;
  - then an i16 min/max pair per bucket, as sample × 16384;
  - this holds −2.0 to +2.0, keeping lossy overshoot; values beyond are clamped.
- **Validation:** any mismatch of magic, format, kind, rate or length raises a
  `FormatException`.
- **Versioning:** a new layout gets a new format number, and readers keep reading older
  formats. Waveforms are stored at 10 ms (about 96 KiB per 4 minutes of audio). Full PCM is
  never stored.

**6. Backup and sync**
- **Classified `deviceLocal`** in `backup_table_coverage.dart`:
  - it is never in a portable backup;
  - a restore leaves it as it is, since it has no foreign key to songs;
  - it is regenerable after a reinstall.
- **Sync:** none. There is no new `CloudArchiveKind` and no Supabase migration, and the sync
  contracts are unchanged.
- **Backup compatibility:**
  - `BackupCompatibility.restorableDatabaseVersions` gains 55, because v55 backups carry
    exactly v54's tables;
  - a v54 build refuses a v55 backup cleanly, as for every earlier bump.
- **Disclosure label:** `settings_data_coverage_test` requires every device-local table to be
  described to users. The new "Not in backups" line, **"Audio analysis of your music
  (loudness, silence and waveforms)"**, was **approved by the owner on 2026-12-13** (Development Package 1).

**7. Tests**
- **New:**
  - `test/core/audio/analysis_cache/`: codec, identity, mapper and repository on SQLite;
  - `test/core/database/audio_analysis_schema_migration_test.dart`:
    - fresh v55;
    - 54 → 55 equal to a fresh install, and idempotent;
    - a populated v54 upgrade keeping every row of every table identical;
    - the constraints;
    - a real backup and restore: the cache stays out of the backup and survives the restore.
- **Updated narrowly:**
  - the version pins, 54 → 55;
  - the table counts, 60 → 61;
  - the device-local set;
  - the "unknown future migration" probe, now 55 → 56;
  - the restorable-version lists;
  - the lists of tables added empty by later migrations.
- **Unchanged:** playback, library identity, listening, charts, sync and the existing
  backup contents.

**8. Next**
- F1-2 (`TrackAnalysisService`), authorised in Development Package 1 (§16).

---

## 16. Development Package 1: Analysis Intelligence, Lyrics & Navigation (record)

Authorised 2026-12-13, after F0-1, F0-2 and F1-1 were accepted. Four independent workstreams,
each with its own commit and targeted tests: F1-2, L1–L3, N1, and the Full Player shortcut.
F2 and later are not authorised. No phone was used.

**Decisions carried forward**
- **F1-1 disclosure wording:** "Audio analysis of your music (loudness, silence and
  waveforms)" is approved, under "Not in backups".
- **Multi-format caching** is deferred, because the owner's library is MP3. Other supported
  formats are still analysed, uncached, without a second identity scheme.

### 16.1 F1-2 Track Analysis Service

**Code:** `lib/features/player/application/services/track_analysis/`.

- **`TrackSourceResolver`** finds a queued recording's cache identity from its own library
  binding: the song and its file path.
  - It uses `AudioContentIdentity.fromBinding` against the file's size and modification time
    now, through the import's file and `content://` opener.
  - It returns no identity when any of these hold:
    - the file is not MP3, so it has no signature;
    - the binding was read under other signature rules;
    - the file changed since its scan;
    - its modification time is unknown.
  - It never writes the binding, rescans or computes a fingerprint.
  - A missing file, or one Sonus may not read, is `unavailable`.
- **`TrackAnalysisService`:**
  - **Cache first.** It answers from the cache on a current, agreeing hit. A stale row (another
    algorithm version, a full hash that disagrees, an unreadable row) is never used: the
    recording is analysed again and the row replaced.
  - **Uncached audio.** Audio without an identity is analysed and kept for the session only,
    in a bounded memory of 8 results keyed by path, size, modification time and algorithm
    version. So it is not decoded twice in a session, and it is never stored.
  - **Partial and failed results** are kept and answered as they are: they are not decoded
    again, so a corrupt or Samsung-FLAC-limited file is not decoded every time it plays.
  - **Retry.** A deliberate `retry` passes over a partial or failed row without removing it;
    only a new result replaces it. A complete result is kept.
  - **Outcomes:** `complete`, `partial`, `failed`, `cancelled` or `unavailable`.
    - The `unavailable` reasons are: no file, missing, permission, decoder busy, decoder
      unavailable, or analysis error.
    - None of these is stored, and an earlier result is left as it was.
  - **Silence.** `silenceConfirmed`, `confirmedLeadingSilence` and `confirmedTrailingSilence`
    are non-null only for a complete, trusted analysis with both boundaries known. A partial
    result never confirms silence: Samsung FLAC endings, unknown trailing silence, and the
    F1-1 phase-cancellation flag stay partial.
  - **Jobs:**
    - one decode at a time;
    - one job per recording, and asking again joins the running job;
    - cancellation while running or while waiting its turn; a job cancelled while waiting is
      never decoded.
  - **Versions.** Lookups require `AudioAnalysis.currentVersion`. `removeOutdatedResults` clears
    other versions once per scheduler lifetime.
- **`PlaybackAnalysisScheduler`:**
  - **What it analyses.** The current recording and the one that plays next: the engine's
    shuffle order while shuffle is on, wrapping under Repeat All. Blocked tracks and tracks
    without a file are skipped (D6).
  - **When.** It starts work only while playback is playing or loading, and only after the
    queue has been still for 3 s, so a new song starts without competition and quick skipping
    analyses nothing.
  - **Changes and pauses.** A new current or next recording cancels work for any other at
    once. Pausing lets a running analysis finish but starts nothing new.
  - **Retries.** A busy decoder is tried again once after 30 s while still wanted. Settled
    recordings (the last 64) are not asked about again.
- **Wiring.**
  - `PlaybackScope(trackAnalysis:)` is null by default, so tests and non-Android hosts analyse
    nothing.
  - `SonusApp` passes `deviceTrackAnalysisService` on Android only. It uses the shared
    `MethodChannelAudioDecoder.shared`; there is now one decoder per process.
- **Fixes to accepted F0/F1-1 code (integration only):**
  - **The decoder is shared.** The native side has one event stream. A second Dart decoder
    instance, the debug harness's, would take the other's events and, when cancelled, stop its
    jobs through `cancelAll`. The harness now uses the shared instance.
  - **Session-only entries.** `CachedAnalysisMapper.prepare` accepts a null identity, producing
    a session-only entry with an empty signature that the schema refuses to store.
    `CachedAudioAnalysis.identified` tells the two apart.
  - **Guard test.** The F0-2 guard "no production caller yet" is narrowed to allowed callers:
    the analysis core, the cache, F1-2 track analysis, and debug.

**Background analysis**
- **Playback already keeps the work alive.** Playback runs through audio_service's media
  foreground service, and its Flutter engine outlives the activity (SN-44). The scheduler
  runs in that engine, so analysis follows playback when Sonus is in the background or the
  screen is locked. There is **no second foreground service, WorkManager job or library
  scan**.
- **Blocker found and fixed.** `MainActivity.cleanUpFlutterEngine` disposed the decode channel
  with the activity, so once the activity was destroyed while music played, every analysis
  would have been `unavailable`.
  - **The fix.** The channel is now bound to the engine (`AudioDecodeBinding`). It holds the
    application context only. A new activity on the same engine keeps it and its jobs; a new
    engine replaces it.
- **Priority.**
  - Decoding runs on the native pool's `THREAD_PRIORITY_BACKGROUND` threads, at most two.
  - F1-2 uses one decode at a time.
  - The final computation runs in a short-lived isolate.
  - Work waits 3 s after a track change.
- **Not verified on the device yet** (QA proposal in the package report):
  - analysis while backgrounded, with the screen locked, and after the activity is destroyed;
  - `content://` sources without an activity;
  - whether analysis is throttled while paused once the media service leaves the foreground;
  - interference with playback.

**Tests:**
- `test/features/player/application/services/track_analysis/` (service, resolver,
  scheduler, isolation guard) and the `PlaybackScope` wiring test;
- the F0/F1 audio and debug suites, re-run.


### 16.2 L1–L3 Lyrics

**L1: the stored offset is applied (defect fix).**
- `TrackLyricsRowMapper` reads `offset_ms` and passes it to `LrcParser.parse(offset:)`.
  Values out of range, or not integers, are ignored.
- **Sign:** it uses LRC's sign: a positive value shows lines earlier.
- **Combination:** it adds to the file's own `[offset:]` tag. Each line is clamped at zero once,
  after both.
- The stored text is never rewritten.
- **Known consequence:** a later import or edit of the synced text keeps the stored offset. That
  is existing store behaviour, unchanged.

**L2: timing controls on the Lyrics page.**
- An "Adjust timing" bar for synced lyrics only, with ±0.1 s and ±0.5 s steps, Reset, and the
  current value announced.
- It is persisted only through the existing `setUserOffset`.
- Saves run in order, and the lyrics are re-read after each save, so the current line,
  auto-follow and tap-to-seek use the shifted times.
- A failed save is reported and falls back to the stored value.

**L3: per-song import and a manual editor.**
- **Import.** "Import from file" (.lrc/.txt) uses the existing `file_picker` and
  `LyricsTextDecoder`.
  - It refuses files over 512 KiB, binary, empty, and `.lrc` files with no timed lines.
  - Content decides whether the text is synced or plain.
- **Editor.** The "Edit lyrics" editor edits plain text and synced LRC text, with
  timed-line validation.
  - It saves through `saveUserEdit` (source `user`); only changed texts are saved.
  - Clearing asks for confirmation and stays cleared after rescans.
  - Display-only provider text is never loaded into the editor, so it cannot become portable
    user text.
- **Untouched:** no audio or sidecar file is written. The cloud upload gate, sync and the schema
  are unchanged.
- **Wiring.** The Lyrics page builds its editing repository from the `AppDatabase` provider. If
  there is no database, the controls are hidden.

**Tests:** 43 new or extended. Lyrics integration regression on the branch: 2,945 passed
(player, lyrics, import, recovery, sync, database).

**Device-dependent:**
- the Android picker showing `.lrc` files, and reading `content://` documents;
- the editor's keyboard and scrolling;
- the feel of the timing bar during playback;
- TalkBack.


### 16.3 N1 Navigation and the Audio Lab workspace; Full Player shortcut

**Header and dock**
- **Header order:** Search → Audio Lab → Imports → Settings, in every chrome with top controls
  (the overlay discs and the legacy AppBar).
  - The controls are 48 dp discs with tooltips, in a keyboard order that matches.
  - Audio Lab uses `science_rounded`; `multitrack_audio` would duplicate the forbidden
    `graphic_eq` brand glyph.
- **Dock:** six destinations: home, hot100, insights, tracks, library, playlists.
  `AppDestination.settings` stays in the enum, because enum names are permanent page-storage
  keys.

**Opening pages**
- **Settings** opens as a pushed page (`_pushOnce('shell/settings')`, the route More already
  used).
  - A page that requests the Settings destination gets that same pushed page.
  - Back returns to the destination it was opened from. Playback and the mini-player are
    untouched.
- **Restored destination:** a `settings` initial destination, as remembered before 1.7, starts
  on Home (`AppShellController`). There is no persisted shell destination today.
- **Audio Lab** (`lib/features/audio_lab/presentation/pages/audio_lab_page.dart`) opens as a
  pushed page (`shell/audio-lab`); it is never a dock destination.
  - **Contents:** a title, an honest intro, and four tool cards that are not tappable, each
    marked "Coming later":
    - Audio Edits
    - Song Highlights
    - Lyrics Studio
    - Transitions
  - **Footer:** a pointer to Settings → Audio & Playback for automatic playback. No playback
    controls live in Audio Lab.

**Audio & Playback**
- **Rename:** the Settings tile and `PlaybackSettingsPage` are now titled "Audio & Playback".
  The preferences model, store and controller are unchanged.
- **No new controls:** no Fusion, EQ, crossfade, gapless or silence trimming. The guard test
  "offers no controls the player cannot honour" is unchanged.
- **Full Player shortcut:** the `_NowPlayingMenu` item "Audio & Playback" pushes the same
  `PlaybackSettingsPage`. Back returns to the player, and no playback command is issued.

**Tests**
- New: header actions, the Audio Lab page, and the shortcut.
- Updated narrowly:
  - seven → six dock;
  - the Settings header disc is now present;
  - Tab orders;
  - the 320 dp fit, with a new 1.3× fallback case;
  - root-shell fixtures;
  - three non-protected 1.5 render tests.

**Protected visual baselines: owner approval required.** The header and dock change fails the
navigation, home and roster goldens and geometry, and the manifest check. The now_playing
baselines and legacy Moments goldens are not affected. Nothing was regenerated. Updating them
needs `tool/protected_manifest_tool.dart update --approval "…"` and regenerated baselines.
**The N1 commits are therefore held locally, not pushed, until that approval.** They sit on
local branch `pkg1-n1-on-97deb27` (3b510e8), rebased on the pushed 97deb27.
- Comparison images for all 25 changed goldens (master, test and diff images) are in
  `C:\Projects\Sonus\test_runs\2026-12-14-pkg1-n1-golden-diffs-by-screen\`: navigation 9,
  home 9, roster 7.
- With N1 included, the full suite ran 11,989 passed, 47 skipped and 89 failed. Every failure
  is a protected golden or geometry check for those three screens (45 in
  `test/visual_baselines`, 44 in their pixel-strict mirror in `test/visual_lab/expression_b2`),
  plus the manifest. Analysis was clean.

**F1-2 and the protected manifest.** `lib/app/sonus_app.dart` is a shared dependency of the
protected screens. Its F1-2 wiring has no visual effect: every protected golden, tolerant and
strict, passes unchanged. It was recorded in the manifest per the baselines README (97deb27).

**Known follow-ups**
- A pushed Settings page shows both the AppBar title and its own large heading. This is the
  existing More-push pattern.
- In the overlay chromes, Settings appears in both the header and More.
- The Full Player hides the Lyrics capsule for a song with no lyrics. So L3's "Add lyrics" and
  "Import from file" can only be reached once the Lyrics page is open. Showing the capsule for
  songs without lyrics changes the protected Full Player layout and needs a wording and visual
  decision.

### 16.4 Proposed device QA session (needs explicit authorisation)

**Install.**
- The isolated QA build is made with `tool/build-qa.ps1`: package `com.sonus.sonus_next.qa`,
  "Sonus QA", profile mode, no account settings (refused otherwise), so it cannot reach the
  cloud.
- It installs beside the production Sonus, which is not touched, updated, force-stopped or
  reconfigured.
- It uses QA-imported copies of a few test files only.
- No system or display settings change, and there are no rotation changes. Launch is with
  `am start`.

**F1-2 background analysis**
1. Play an MP3 queue in the foreground. After about 3 s the current, then the next, recording is
   analysed. The cache rows appear in the QA app's database, read with `run-as`.
2. Lock the screen while playing. Analysis still completes for the next track.
3. Background the app (Home) while playing. Same result.
4. Destroy the activity (Back out of the root, or recents swipe-to-close only if playback
   continues) while playing. Analysis continues; this checks the engine-bound decode channel.
5. Skip quickly through 5 tracks. Only the settled pair is analysed, and the abandoned jobs
   are cancelled (logcat `sonus.track_analysis`; the decoder `cancelled` events).
6. Replay the same songs. No new decode happens: the result is a cache hit.
7. A FLAC or M4A file. It is analysed uncached, and the Samsung FLAC ending stays partial and
   unconfirmed.
8. A `content://` (SAF-imported) track, with and without an activity.
9. Pause for more than 10 minutes mid-analysis. Check for throttling or a freeze, and that it
   resumes or cancels cleanly.
10. Check for playback interference: no audible glitches or underruns during analysis, and
    CPU and battery during 30 minutes of playback.
11. A missing file (deleted QA copy) and a corrupt file. The results are `unavailable` and
    `failed`; nothing crashes.

**Lyrics L1–L3**
12. Timing bar: ±0.1/0.5 s and Reset during playback. The current line follows, tap-to-seek
    lands on the shown line, and the value persists after restart.
13. Import `.lrc` and `.txt` through the Android picker, from Downloads and from a SAF
    location. `.lrc` files must be visible. Then import a bad file.
14. The editor: keyboard, scrolling, save, clear and discard on a real device. TalkBack
    announcements.

**N1 navigation**
15. The header with four discs at 360/384 dp and with large text. TalkBack and keyboard focus
    order.
16. Settings and Audio Lab pushed over a playing song. Android Back and gesture Back return
    correctly, and the mini-player stays.
17. Full Player → Audio & Playback → Back while playing. Playback is uninterrupted.
18. Audio Lab in high-contrast and Daylight themes.

---

## 17. AutoLyrics: product requirement and workstream (owner, 2026-12-14)

**Status: planning only.** Nothing is implemented and no dependency is added. Development
Package 1 continues unchanged.

**Classification (owner, second clarification, 2026-12-14).**
- AutoLyrics is a **core Sonus 1.7 acceptance requirement** (§11 item 6a), not a deferred
  convenience.
- It is **automation-first.** Manual transcription, lyric entry, importing and synchronisation
  are **not acceptable prerequisites** for using it. The owner's workflow is downloading MP3s
  and importing them, and the owner will not find, type or time lyrics.
- Manual editing, imports and timing adjustments are optional fallback tools only.

### 17.1 Requirement R-AL (owner's words, condensed)

Sonus Lyrics must eventually transcribe and synchronise lyrics directly from imported
recordings. The owner cannot find, import or manually synchronise lyrics for every MP3. The
intended experience:

> Import a song → Sonus identifies missing lyrics → Sonus generates a transcript → Sonus
> synchronises it with the audio → lyrics appear in the Full Player.

Once enabled, it needs little or no manual intervention. Import, manual editing and timing
controls (L1–L3) are supporting features, not the primary goal.

**Requirements**
1. Automatically identify recordings missing usable lyrics.
2. Prefer existing trusted lyrics before generating replacements.
3. Investigate local, on-device singing-transcription models.
4. Investigate vocal separation where it materially improves accuracy.
5. Produce accurate line-level timestamps; word-level synchronisation is an advanced goal.
6. Handle repeated choruses, layered vocals, instrumentals and uncertain transcription
   conservatively.
7. Keep user-edited lyrics as the highest authority.
8. Respect the existing lyrics provenance, backup and licensing rules.
9. Never fabricate confident-looking lyrics when recognition is unreliable.
10. Process newly imported songs automatically, without interrupting playback.
11. Process audio on-device by default. Never upload recordings without explicit authorisation.
12. Offer simple correction and regeneration.

Feasibility and quality must be established before fully automatic results are promised.

**Pipeline order (owner, second clarification)**
1. Automatically identify songs missing lyrics.
2. Retrieve usable synchronised lyrics from **authorised sources** when available.
3. Otherwise, automatically transcribe the song's audio.
4. Automatically generate and apply synchronisation timestamps.
5. The lyrics appear in the Full Player without manual preparation.

Throughout: prioritise accurate results, preserve user edits, handle uncertainty honestly, and
avoid repeated user intervention.

**Local first, alternatives documented.** AL0 determines whether local transcription delivers
acceptable quality and performance on Android. If it does not, AL0 documents the alternatives,
including **optional cloud-based processing**. That processing would require explicit,
revocable consent (off by default), with privacy protections (what is sent, retention,
deletion), a review of the provider's terms (including rights over the returned text) and a
cost evaluation (per song and per library). Nothing is sent without that consent.

### 17.2 Fit with the existing architecture (verified in code, 2026-12-14)

- **Source and precedence:** `LyricsSource.generated` already exists
  (`lib/core/lyrics/lyrics_provenance.dart`). It is "never official", carries a confidence
  (`plain_confidence` / `synced_confidence`), and ranks lowest in `LyricsPrecedence`. So:
  - generated text never replaces a user edit, embedded, sidecar or provider text (req. 2, 7);
  - any later trusted source replaces it.

  AutoLyrics writes through the same precedence path as every other writer. No new authority
  is needed.
- **Missing-lyrics detection** (req. 1) can read `track_lyrics` presence, `hasLyrics`
  semantics and the provenance columns. It does not decode any audio.
- **Correction** (req. 12) already exists: L3's editor saves a user edit, which then outranks
  the generated text permanently; L2 adjusts timing. Regeneration replaces only
  `generated`-source text.
- **The analysis pipeline is not sufficient** (owner instruction 5).
  - F0-2/F1-2 decode to measure loudness, silence and peaks. They keep no PCM and run no model.
  - Transcription needs a different audio path: full-length 16 kHz mono PCM (model-dependent),
    possibly a separated vocal stem, a model runtime and model files, and much more compute than
    analysis.
  - The scheduling lessons carry over: bounded, cancellable, lower priority than playback,
    inside the playback lifecycle (§16.1). The audio path and the cost do not.
- **Licensing and backup.** Generated text reproduces copyrighted lyrics as heard. Before
  generated text enters backups or sync, the owner decides how it is treated: as Sonus output,
  or like `displayOnly` provider text. The cloud upload gate stays off regardless (§10).
- **Scheduling.** "Process newly imported songs automatically" conflicts with D6 (no
  library-wide or charging/idle batch analysis in 1.7). An AutoLyrics queue limited to newly
  imported songs, run while charging or idle, needs an explicit D6 amendment.

### 17.3 Workstream

| Ticket | Scope | Gate |
|---|---|---|
| **AL0** | Feasibility and performance investigation (below). Report only; no app code, no dependency. | Next lyrics step; owner schedules it |
| AL1 | Missing-lyrics detection (automatic, at import and for the existing library) and an AutoLyrics status per song (none, pending, generated with confidence, failed, skipped as instrumental). | AL0 report |
| AL1b | Authorised-source retrieval of synchronised lyrics (pipeline step 2). This turns L7-R into an automatic step, still subject to D5: the provider, its terms and its licence tier (`cacheable`/`displayOnly`/`noStore`), with off-by-default consent because artist, title and duration leave the device. | D5 decision |
| AL2 | **Opportunistic alignment:** time existing plain text (embedded USLT, `.txt` sidecar, user plain text) against the audio, giving line timing as `generated` synced text with confidence. Trusted text is used and only the timing is produced, so it is likely the most accurate first win. It only applies where text already exists; it never requires the listener to provide text. | AL0 shows acceptable line-timing error |
| AL3 | Transcription plus alignment for songs with no text at all, with conservative confidence gating: unreliable lines are withheld, never shown as confident. | AL0 shows acceptable sung-lyrics accuracy |
| AL4 | Automatic processing of newly imported songs (and a bounded backlog of existing ones), with no user action, bounded and cancellable, never during playback-critical work. | D6 amendment |
| AL5 | Review UI: "Generated" labelling, confidence display, accept/correct (L3) and regenerate. | AL2 or AL3 |
| AL6 | Word-level timing (advanced goal). | AL2/AL3 accepted |
| AL7 | Optional consented cloud processing, only if AL0 shows local quality or performance is insufficient. | Owner decision on AL0's alternatives (consent, privacy, terms, cost) |

### 17.4 AL0 investigation plan (no implementation, no new dependency)

**Candidates to evaluate.** These are names to investigate, not choices; each licence and
claim is verified in AL0.
- Transcription: Whisper-family models through on-device runtimes such as whisper.cpp, ONNX
  Runtime or TFLite, in tiny/base/small sizes and quantised variants; other open ASR models
  with permissive licences.
- Alignment: forced alignment of known text (CTC-based aligners such as wav2vec2/MMS-style
  models), Whisper word/segment timestamps, and DTW-based approaches.
- Vocal separation: open source-separation models (Demucs/MDX-class, and smaller mobile-oriented
  ones). Measure whether they improve accuracy enough to justify their cost.

**Measures, per candidate**
- Sung-lyrics accuracy: word error rate on a small, private, on-computer evaluation set from the
  owner's own library. References come from songs that already carry trusted lyrics (embedded
  SYLT/USLT, `.lrc` sidecars), so the owner is not asked to type or time anything. Audio never
  leaves the machine.
- Line-timing error: median and 95th percentile against hand-synced references.
- Behaviour on choruses, layered or backing vocals, rap, non-English songs and instrumentals
  (false lyrics on an instrumental are a failure).
- Confidence calibration: can low-quality output be detected and withheld?
- Android: runtime and ABI support (arm64), NDK/JNI or plugin route, model size (APK vs on-demand
  download), RAM peak, time per minute of audio on the S26 Ultra, thermal and battery cost,
  interaction with playback (needs a separately authorised device session).
- Licences: model weights and runtime (commercial and redistribution terms), and the
  training-data terms where stated.
- End-to-end automation: the share of imported songs that reach usable lyrics with zero user
  action, and how often a song needs intervention.
- If local falls short: cloud alternatives (speech or lyrics-transcription APIs and
  lyrics-sync providers), with privacy, terms, retention, accuracy and cost per song or library
  compared. Desk research only; nothing is uploaded during AL0.

**Deliverable.** An AL0 report with a recommendation, a go/no-go per ticket, and proposed
decisions on:
- model and runtime;
- separation (yes/no);
- confidence thresholds;
- the backup/sync policy for generated text;
- the D6 amendment.

Desktop measurements come first; device measurements are proposed as one QA session needing
authorisation.

## 18. Full development (owner authorisation 2026-12-14) and F2 record

### 18.1 Working arrangement
- **Authorisation (owner, 2026-12-14):** the whole approved 1.7 roadmap, in continuous
  milestones:
  - F2–F6;
  - Audio Lab tools S1–S4 (plus F8 where the engine supports it);
  - AutoLyrics AL0–AL7.
- **Decision gates still apply:**
  - D3 accounting must be approved before anything that depends on it, including F4/F5
    overlap counting, edits honoured in playback (A7) and non-counting previews inside the
    queue (A8);
  - switching the default playback engine needs device validation;
  - no uploads and no paid services;
  - no destructive migrations, and no change to package identity or signing.
- **The phone is off-limits** until the owner authorises a consolidated QA session (§18.4).
- **Parallel workstreams:**
  - Studio S1–S4: worktree `pkg2-studio`. It owns schema v56; no other workstream changes the
    schema meanwhile.
  - AutoLyrics AL0: worktree `pkg2-autolyrics-al0`, report only.
  - Fusion engine: on this branch.

### 18.2 F2 record: native two-deck mixing proof of concept (F2-1, F2-2)
**Code** (`android/app/src/main/kotlin/com/sonus/sonus_next/mix/`)
- **`MixerBus`.** One stereo float timeline. Every action names a bus frame (decks start and
  stop, gain ramps, EQ, loudness) and is applied at that exact frame, independent of block size.
  - Per-sample gain automation (`GainRamp`/`GainSchedule`; curves `linear`, `equalPower` and
    `exponential` are permanent keys);
  - a per-deck three-band EQ (RBJ biquads, coefficients interpolated, so no zipper);
  - per-deck loudness gain (20 ms smoothing);
  - a stereo-linked true-peak lookahead limiter on the master (`TruePeakLimiter`: 4×
    oversampled peak detection, held-minimum plus moving-average gain, exponential release,
    exact pass-through below the ceiling).
- **`PcmRing`.** A single-producer/single-consumer ring per deck. Back-pressure: ExoPlayer's
  `handleBuffer` returns false while the ring is full. Flushes on seek are race-safe.
- **`DeckPcmIngest` and `DeckAudioSink`.** ExoPlayer keeps extraction, decoding, gapless
  metadata, seeking, SAF and errors. The sink:
  - converts 16/24/32-bit and float PCM to stereo float;
  - trims encoder delay and padding exactly;
  - resamples to the bus rate when they differ (`StreamingResampler`: 64-tap Kaiser windowed
    sinc, exact timeline);
  - reports the deck's heard position (mixer read index minus output latency) as ExoPlayer's
    clock.
- **`AudioTrackOutput` and `MixRenderThread`.** One float AudioTrack at the device's native
  rate, with a buffer of platform minimum × 4, rendered in 1,024-frame blocks at audio
  priority. Pausing stops the bus timeline.
- **`SonusMixEngine` and `MixPocChannel`** (`sonus/mix_poc`):
  - two decks with focus disabled per deck; the engine owns focus once;
  - pre-roll (both decks ready, ≥250 ms buffered), then the scripted transition;
  - optional bass swap at the midpoint;
  - soak mode (repeat for N minutes);
  - stats: deck B start error, deck and output underruns, limiter reduction, render CPU time,
    heap and battery.
- **Debug harness:** `lib/debug/mix_poc/` (separate entry point, refuses release builds; test
  guard: nothing outside `lib/debug` imports it).
- **Not wired** to the queue, the media session, analytics or the library database.
- **Dependency:** `androidx.media3:media3-exoplayer:1.4.1` is declared directly. It is the
  version just_audio already ships, so no new library enters the APK.

**Host evidence** (JVM tests: 33 new, 106 Kotlin tests in all, 0 failures; Dart debug tests 23,
0 failures)
- **Sample accuracy:** the same crossfade rendered in blocks of 1,024, 333 and 1 frame is
  bit-identical. Every output sample equals A·g_out + B·g_in to 1e-6. Deck B's first frame
  lands exactly on the planned bus frame (start error 0 frames) when pre-rolled. A late deck's
  lateness is measured, not hidden.
- **Equal power:** cos² + sin² = 1 within 1e-5 across the ramp. All curves are continuous and
  monotonic.
- **Resampler:** 44.1→48 kHz 1 kHz tone THD+N < −80 dB; passband within 0.1 dB to 18 kHz;
  48→44.1 kHz with 23 kHz content gives aliasing < −60 dB; exact output length and timing.
- **EQ:** designed and measured responses match to 0.05 dB. Flat EQ is bit-exact
  pass-through. A −40 dB bass kill moves with no sample step above the signal's own slope.
- **Limiter:** quiet material is bit-exact (only delayed). An fs/4 inter-sample-over test
  signal is held to ≤ −0.7 dBTP at a −1 dBTP ceiling (measured with independent 16×
  interpolation). A hot two-deck sum is limited with no hard clipping.
- **Ingest:** mono to stereo; gapless trim exact to the frame; back-pressure without loss;
  positions map ring frames to media time across a seek; 44.1 kHz deck to 48 kHz bus with
  exact timing.
- **Real-time pacing:** two producer threads with random decode stalls (up to 60 ms) and one
  real-time consumer, 3 s with one-second rings: 0 deck underruns, deck B start error 0.
- **Host CPU:** 20 s of two resampled decks, EQ moving, gain automation and limiter took
  ingest 342 ms and render 377 ms, 27.8× real time (3.6% of one host core). The phone cost is
  unmeasured.
- **Offline listening renders** (32-bit float WAV), in
  `C:\Projects\Sonus\test_runs\2026-12-14-f2-offline-evidence\`: an equal-power crossfade
  and a crossfade with bass swap at the midpoint (generated material). Both pass an automatic
  click check (second difference).

**F2 exit criteria: status**
- **Zero underruns on the phone at the normal buffer size:** **unverified (phone).** Host
  pacing passes.
- **Gain automation per sample:** met (host, bit-exact tests).
- **Deck start alignment of 1 ms or better in the mixer timeline:** met in the mixer
  timeline (0 frames when pre-rolled). On the phone it depends on pre-roll, which the harness
  measures (`deckBStartErrorMs`).
- **CPU, memory, a 30-minute battery loop, audible zipper or clicks with real music:**
  **unverified (phone).**

**Review before F3 (owner instruction: architecture, automated tests, offline evidence)**
- **Architecture:** matches feasibility §4 (C2). ExoPlayer remains responsible for decoding
  and gapless, and the bus for timing.
- **No fundamental correctness defect is known on the host.**
- **Risks carried into F3:**
  1. ExoPlayer's renderer calls the sink's `configure` per stream for gapless playlists. The
     trim logic follows that contract, but a real-album gapless check is device QA.
  2. Positions use AudioTrack's playback head (a timestamp-based refinement is an F3 task).
  3. Resampling cost on the phone (the 64-tap filter runs only for decks whose rate differs
     from the output rate).
  4. A deck's ExoPlayer clock stalls while the bus is paused; this is intended, and needs an
     F3 check against the coordinator's position expectations.

  These are F3 integration tasks, not blockers. F3 proceeds with `JustAudioPlaybackEngine` as
  the default and the fallback. Switching the default needs device validation (D4 gate).

### 18.3 Car playback compatibility (release requirement, owner 2026-12-14)
**Audit of what exists (2026-12-14, before any playback architecture change)**
- **Above the engine** (`lib/features/player/application/services/media_session/`): the media
  session and Android Auto.
  - `SonusAudioHandler` (audio_service `BaseAudioHandler`) maps the coordinator's single
    `PlaybackState` to the media session (`media_session_state_mapper.dart`).
  - Android Auto browsing is read-only: `media_browse_catalog.dart` and
    `media_browse_library.dart`, with `MediaBrowserService` exported and
    `automotive_app_desc.xml` declared (SN-45).
  - Voice and assistant requests go through `voice_request_resolver.dart`.
  - Media buttons (steering wheel, headsets) arrive through the `MEDIA_BUTTON` receiver.
  - Artwork for car hosts is served through `artwork_content_uris.dart`.
- **All of this sits above `PlaybackEngine`.** A `NativeMixPlaybackEngine` that implements
  the same interface and emits one logical `PlaybackState` keeps every one of them unchanged.
  This is the existing architecture, so no new automotive engine is needed.
- **Inside the current engine, and therefore owned by F3-2 in the native engine:**
  - audio focus and interruptions (navigation prompts, calls, assistants). Today `audio_session`
    is configured `music()` and just_audio handles interruptions and ducking.
  - becoming-noisy and route changes (Bluetooth or wired disconnect pauses).

**Requirements for F3 onward**
- One logical player and one media session; decks are invisible to the session, notification
  and Android Auto.
- During a transition:
  - the reported current item flips once, at the handoff point;
  - next and previous act on the logical queue;
  - metadata never shows the incoming track early or twice;
  - pause pauses both decks;
  - a focus loss pauses or ducks the whole engine;
  - a disconnect pauses the whole engine.
- Accounting during overlap follows the D3 decision only.
- No driver-facing editing UI (Audio Lab is never shown in Android Auto, per §10).
- **Automated coverage:** F3-4 transplants the existing media-session, voice and browse,
  system-controls and listening-hardening tests onto the native engine through a simulated
  native channel, plus transition-time cases (command mid-overlap, focus loss mid-overlap,
  noisy mid-overlap).

### 18.3a F3 record: the native engine as the app's player (F3-1, F3-2, F3-4; host only)

**Design.** The engine is one logical player. `NativeMixAudioPlayer` implements the existing
`PlaybackAudioPlayer` contract, so `JustAudioPlaybackEngine` runs its hardened queue, shuffle,
repeat, BUG-05/BUG-11 and restoration logic unchanged on top of it. The media session,
notification, Android Auto browse, voice requests and listening accounting sit above that
engine and never see a deck.
- **Dart owns:** the queue, play order and repeat. It tells the native side "current + next"
  through `MixDeckPlatform` (`sonus/mix_player` and its events channel). Queue entries carry
  tokens, so a late event about a removed item is ignored.
- **Native (`SonusMixPlayer`):** deck 0 of the `MixerBus` is an ExoPlayer whose playlist is
  only [current, next], which gives a gapless advance. Repeat One uses ExoPlayer's own repeat.
  Deck 1 is reserved for Fusion (F4/F5) and silent.
- **Output:** it runs only while ExoPlayer plays the deck (the sink's play and pause), and it is
  flushed on every deck flush (a seek or a new item), so the old audio is never heard after a
  new one is asked for.
- **Load bound:** a load that never becomes ready answers after 10 s so it cannot block the
  command queue.
- **F3-2, interruptions:** the engine owns focus and "becoming noisy" (`InterruptionPolicy`,
  matching today's just_audio and audio_session behaviour):
  - a call pauses, then resumes unless the listener paused meanwhile;
  - a permanent loss pauses for good;
  - a navigation prompt ducks (the system ducks on API 26+, and the engine ramps on older
    versions);
  - unplugging, a Bluetooth disconnect or a car disconnect pauses for good.
- **Kill switch:** just_audio stays the default and the fallback. `playback_engine_selection.dart`
  picks the native engine only with `--dart-define=SONUS_PLAYBACK_ENGINE=nativeMix` on Android.
  A test checks that `tool/build-release.ps1` never passes it. Changing the default needs the
  device validation below (D4).

**Evidence (host).**
- New Dart tests: 18 for the native player and channel, 4 for engine selection.
- Kotlin: 117 unit tests, 0 failures, including 8 for the interruption policy and 3 for channel
  parsing.
- Host CPU: 25.7× real time. An earlier run under heavy host load (88%) measured 12.1× and
  failed the 20× floor; the floor was not lowered.
- **Regression transplant (F3-4):** with `--dart-define=SONUS_NATIVE_MIX_TRANSPLANT=true`, every
  `SimulatedJustAudioPlayer` delegates to `NativeMixAudioPlayer` over a simulated native deck.
  `test/features/player`, `test/features/analytics` and `test/features/shell` ran with
  **1,740 passed, 0 failed** (`C:\Projects\Sonus\test_runs\2026-12-14-f3-transplant-1`).
  The same suites pass without the define.

**Known limits and open items.**
- Normal speed only.
- There is no runtime fallback if the native engine fails to start; it reports an error
  instead. A fallback is needed before any default switch.
- Seek and the new-item flush rely on the AudioTrack head resetting on flush. This is device
  QA item F3-5.
- Transitions and overlap accounting are not part of F3 (F4/F5, gated by D3).

### 18.3b F4 record: loudness levelling, EQ presets and the Sound settings (F4-1, F4-4, F4-5; host only)

**Scope.**
- **Done:** F4-1 (settings model and page), F4-4 (loudness) and F4-5 (EQ presets).
- **Waiting:** F4-2 (crossfade and the gapless toggle) waits for the D3 accounting approval, and
  F4-3 (silence trimming) waits for A6. Both are absent from the Settings page, and a guard test
  keeps them out.
- **Gapless:** native-engine playback is already gapless (F3); there is no toggle.

**Behaviour.**
- **Volume levelling:** off (the default), per song, or per album.
  - Target: −14 LUFS.
  - A boost is limited so the song's true peak stays at or below −1 dBTP.
  - Gains are bounded to −15…+6 dB.
  - Album gain combines the album edition's measured songs by energy and is limited by the
    loudest true peak.
  - A song that is not measured plays at its own level.
- **Source of measurements:** the F1-1 analysis cache, read through the same binding and F1-2
  resolver as the waveform, so a changed file is never levelled with an old measurement.
- **How gains reach the deck:** a song's gain travels with it to the deck when known, so the
  gapless advance switches level at the item change. A gain looked up later is applied at once
  (20 ms smoothing).
- **EQ presets:** seven presets on the mixer's three bands: Flat, More bass, Less bass, Vocals,
  Brighter, Warmer and Low volume. All are within ±6 dB and smoothed by the mixer.
- **Engine scope:** both settings exist only where the engine applies them (the native engine).
  With the default just_audio engine the page is unchanged. The files are never changed.
- **Preferences:** the document stays version 1 and the fields are additive, so older builds
  and older files read each other.
- **Bug fixed on the way:** turning "Remember shuffle and repeat" on or off rebuilt the
  preferences and would have reset loudness and EQ. It now keeps them, and a test covers it.

**Evidence (host).**
- 20 tests in `test/features/player/f4`: the gain rules, presets, preferences, the controller,
  and native-player gains over the simulated deck.
- Settings: the guard is tightened (it also rejects the new labels with the default engine), and
  a new test covers the native engine's Sound section.
- Kotlin channel tests now cover item gains.

**Wording awaiting approval:**
- the section "Sound";
- the controls "Volume levelling" (Off, Per song, Per album) and "Equaliser" (the seven preset
  names above);
- the three levelling explanations;
- the footer about files never changing.

**Device QA (added to §18.4):**
- levelling between a loud and a quiet song;
- album mode on a dynamic album;
- the gain change at a gapless boundary (no audible step);
- each EQ preset for distortion against the limiter.

### 18.4 Consolidated device QA backlog (running list; nothing here has passed)
**Package 1** (from §16.4; not run, cancelled on 2026-12-14 before any check)
- F1-2 items 1–11.
- Lyrics items 12–14, plus the Full Player Lyrics empty state with Import and Add.
- N1 items 15–18.

**F2 mixing proof of concept** (QA build, debug harness `lib/debug/mix_poc/mix_poc_main.dart`)
1. Two MP3s at 44.1 kHz on the 48 kHz output: an 8 s equal-power transition. Record deck B
   start error, output and deck underruns, and listen for clicks or zipper.
2. Bass swap variant.
3. Mixed rates (44.1 + 48 kHz) and a FLAC.
4. A `content://` (SAF) source.
5. 30-minute soak: underruns, render CPU, heap and battery delta.
6. Focus: a notification sound, a navigation prompt and a call during playback. The whole
   engine pauses.
7. Screen off and app in the background during the soak (debug harness only, so no media
   session; noted as a limitation).

**F3 native engine** (QA build with `--dart-define=SONUS_PLAYBACK_ENGINE=nativeMix`)
1. Album playback: gapless advance between tracks of a gapless album; no click at the boundary.
2. Queue, shuffle, Repeat One and Repeat All, Next and Previous, and queue edits while playing.
   The notification and lock screen match the app.
3. Pause and resume with no lost audio; screen off and background for 30 minutes.
4. Restore after the app is killed: same song and position, paused.
5. Seek: nothing of the old position is heard (AudioTrack flush and head reset).
6. A missing file and a revoked `content://` permission: the error, then the next song.
7. Focus: a call (pause, then resume), another music app (pause for good), a navigation prompt
   (duck), unplugging (pause for good).
8. Listening stats: one qualified play per song, as with just_audio (compare one album).
9. F4 levelling: a loud and a quiet song in a row, per song and per album; no audible step at a
   gapless boundary when the gain changes.
10. F4 EQ: each preset on a loud master; listen for limiter pumping or distortion.

**F6 rhythm analysis** (QA build with `--dart-define=SONUS_RHYTHM_ANALYSIS=true`; off in normal
builds by owner decision 2026-12-14, see `SONUS_1_7_F6_ANALYSIS.md`)
11. Cost: main-isolate time per chunk, UI jank and analysis speed during playback, with the flag
    on and off (Q1); peak memory (Q2); heat over a 30-minute queue (Q3).
12. Real-music accuracy and confidence calibration on 30+ owner tracks across genres, reported
    separately from the synthetic results (Q4); downbeats and phrase starts checked by ear (Q5).
13. Turning the flag on: cached songs are re-analysed exactly once when queued, nothing else
    changes (Q6). Normal builds: no re-analysis at all.

**AutoLyrics (AL1/AL2 and O5; nothing transcribes on a device yet)**
14. Upgrade v56 to v57: `auto_lyrics_status` exists and is empty; nothing else changes.
15. Import a song without lyrics: its status row appears; a rescan with an `.lrc` clears it.
16. Backup and restore on the device: the backup holds no generated text; a restore keeps the
    local generated text and status rows; a corrected generated text travels as the user's.
17. Duplicate merge and permanent deletion with status rows present.
18. Once an engine exists: alignment on owner songs that already have SYLT or `.lrc` lyrics,
    phone transcripts compared with the host ones, O3 thresholds recalibrated.

**Playback UI and media session**
- **SONUS-1.7-MEDIA-SESSION-01** (owner report, 2026-12-24): Android's media controls showed a
  different Madison Beer song from the one in Sonus's mini-player. The media card showed `SW5`.
  First confirm which app owned the card (its source app, and a read-only
  `dumpsys media_session` for the active sessions' packages). Only if Sonus owned it, decide
  between stale media-session metadata and a UI synchronisation defect. Do not assume Sonus is
  responsible. Evidence: `C:\Projects\Sonus\test_runs\2026-12-24-media-session-01\`.
  Preserve the screenshots unchanged.

**Car and automotive** (after F3)
- Bluetooth car head unit: play, pause, next and previous from the steering wheel; metadata
  and artwork; a transition mid-drive; a navigation prompt during a transition (duck or
  pause); a call during a transition; a Bluetooth disconnect mid-transition.
- Android Auto: browse, play from the catalogue, voice "play X", queue next and previous
  during a transition, no doubled or flickering metadata.
- Wired and USB output: playback, unplug pauses.

## 19. Development Package 2: Audio Lab Studio, S1-S4 (record)

Branch `pkg2-studio` (from `40588a6`), local commits only. Not installed or
checked on a device.

**S1: schema v56 (`audio_edits`, `song_marks`).** Additive; no downgrade.
- Both tables reference `songs` with `ON DELETE CASCADE` and are soft-deleted
  (`deleted_at`). Unique partial indexes allow one live default edit and one
  live preferred preview per song. Fade curves are the permanent keys
  `linear`, `equalPower` and `exponential`. Gain is stored between -60 and
  +24 dB; the editor allows -24 to +12 dB.
- `sort_order` on `song_marks` is reserved (null); highlights are listed by
  time.
- Backups: portable data, optional in every backup, restorable from v56.
  Local only: never synced (Settings coverage label "Song Highlights and Audio
  Edits", wording pending owner review).
- Restore: rows of user-deleted songs are dropped; rows of merged songs
  follow the merge, and a kept song's own default or preview wins.
- Duplicate merges repoint both tables to the kept song
  (`MergeHistoryRemap.repointStudio`); permanent deletion removes them.

**S2: waveform.** Read from the F1-1 cache through the F1-2 track source
resolver. Audio Lab never analyses or schedules analysis: the analysis service
lives inside the playback scope and its scheduler cancels other requests, so a
one-off request would need a playback-scope change. Without a waveform Audio
Lab says why. For example, a song not yet analysed is analysed while it plays;
non-MP3 or changed files cannot be cached. Every waveform gesture has a
numeric alternative: adjustable steppers with 48 dp buttons and typed values.

**S3: Song Highlights.** Points and passages per song, with an optional title
and note and one preferred preview. They can be edited and removed (soft
delete).

**S4: Audio Edits.** Named edits per song with trim, fades with curves, gain
and one default. Each edit records the source file's audio signature when it
is created, and Sonus warns when the song's current files no longer match it.
Edits are metadata only: no audio file is written.
- The default flag is stored and shown only. Normal playback honours it only
  after A7 (D3) is approved and F3 lands.

**Previews.** `StudioPreviewPlayer` is a separate, non-counting interface. It
never goes through `PlaybackCoordinator` or analytics (proposed A8). The
production binding is unavailable and says "Previews arrive with the new
playback engine."

**Entry points.**
- Audio Lab: the Song Highlights and Audio Edits cards open a song list. They
  replace those tools' "Coming later" cards.
- Track Studio: an "Audio Lab" section, shown only where the library scope
  provides the studio.

No protected-manifest file was edited.

## 20. F4-2/F4-3/F5 planning record (Development Package 7, 2026-12-15)

Branch `pkg7-fusion-planning` (from `285605e0`), local commits only. Authorised by the owner
decisions of 2026-12-15 (`SONUS_1_7_DECISIONS_D3_A6_AL5.md` §7). **Planning only:** pure Dart
rules with unit tests. Nothing here is connected to the engine, settings, preferences, UI,
schema or listening accounting. Not run on a device. **Musical quality is unverified until
listening QA (F5-4).**

### 20.1 What was built

All under `lib/features/player/`:

| Piece | File | Role |
|---|---|---|
| Inputs | `domain/transitions/transition_facts.dart` | `TrackAnalysisFacts`, `TrackTransitionFacts`, `TransitionPairFacts`, `PlaybackBounds`, `AlbumContinuity`: plain data, null = unknown |
| S-A6 | `domain/transitions/silence_window_policy.dart` | `SilenceWindowPolicy.windowFor(track, skipSilence:)` → `PlaybackWindow`; `protectionOf`, `ineligibilityOf`, `mayTrim` |
| Protection | `domain/transitions/transition_protection.dart` | `AlbumContinuityClassifier`, `LiveRecordingClassifier`, `PairProtectionClassifier` |
| C | `domain/transitions/transition_curves.dart` | Mirrors the native `GainRamp` curves; `crossoverOffset` = first ms where in-gain ≥ out-gain |
| Crossfade | `domain/transitions/crossfade_planner.dart` | `CrossfadePlanner.plan(pair, CrossfadeSettings)` (F4-2) |
| Fusion | `domain/transitions/fusion_planner.dart` (+ `fusion_parameters.dart`, `fusion_sides.dart`, `energy_profile.dart`, `transition_edges.dart`) | `FusionPlanner.plan/decide(pair, FusionSettings)` (F5-1/F5-2) |
| Facts | `application/services/transitions/transition_facts_resolver.dart` (+ `transition_analysis_mapper.dart`) | `TransitionFactsResolver.resolvePair(current, next, sameEntry:)`: read-only, cache + library |

The `transition_plan.dart` contract is unchanged.

### 20.2 S-A6 rules as implemented

- **Off** → `PlaybackWindow.full()`. An **Audio Edit** always plays its own bounds (reason
  `protected`), switch on or off.
- **Protected** (reason `protected`, full file): "Keep silence", live, continuous album,
  **album continuity unknown**, shorter than 30 s.
- **Not eligible** (reason `notEligible`, full file): no analysis; not `complete`; not
  `silence_trusted`; another analysis version; identity not verified (file changed since its
  scan, or a session-only result); any reliability flag; declared or decoded duration unknown;
  durations apart by more than min(1 %, 1 s); either silence unknown.
- **Trim:** leading acts at ≥ 0.5 s and ≤ 5 s of detected silence, start = first sound − 0.2 s;
  trailing acts at ≥ 1.0 s and ≤ 15 s, end = last sound + 0.5 s. Detected silence above the
  maximum → nothing at that end. Ramps 5 ms / 20 ms unless the trimmed region is known digital.
  Internal gaps are never boundaries (hidden tracks are untouched; a > 15 s tail is kept).

### 20.3 Protection rules

- **Continuous boundary:** both sides trusted, one side sounds at the edge (≤ 50 ms of silence)
  and the joined gap is ≤ 300 ms. An edition is continuous if any consecutive boundary is;
  **unknown** if any boundary is unknown and none is continuous; otherwise not continuous. A
  one-track edition is not continuous.
- **Pair protection** (gapless, no trimming): only when the next song directly follows the
  current one in the album's own order (so shuffle and out-of-order play are not protected), and
  the album (or the pair's own boundary) is continuous, or both are live. Fusion also protects a
  consecutive pair whose boundary is unknown; the conventional crossfade does not.
- **Live:** titles only: the song's `live` characteristic or version label; `(…live…)` /
  `[…live…]`; ` - Live…`; a title starting "Live at/in/from"; "Unplugged"; "in Concert". "Live
  Forever", "Alive", "Live and Let Die" are not live. **No crowd-noise heuristic:** F0-2 measures
  level, not content, so it cannot tell crowd noise from music.
- **Gapless metadata:** the library imports no gapless tag today, so the resolver passes false.

### 20.4 Crossfade (F4-2)

Fixed user duration, equal-power both sides, kind `fade`, origin `crossfade`, exit at the
outgoing window end (S-A6 window when the switch is on), entry at the incoming window start. C =
half the overlap. Guards: no overlap when either song is < 30 s; the overlap is **shortened** to
⅓ of the shorter played length; protected pairs, Repeat One and a zero duration play gapless
(`cut` when the windows left out silence). It never drops content.

### 20.5 Fusion v1 (F5-1/F5-2)

**Pipeline.** Analyze (per side: confidence, energy profile, last sound, hard ending, hidden
track, audible tail) → candidates (always gapless-or-cut and the personality's short fade; blends
of 6/8/10/12 s up to the personality maximum) → evaluate (guards, then a score) → select (the
best accepted blend scoring ≥ −6; else the fade if accepted; else gapless/cut). Ties go to the
shorter overlap, then the smaller drop: deterministic. Kinds: gapless, cut, fade, blend; no
beatMix, and **F6 rhythm data is not read** (it stays off by default).

**Confidence.** `trusted` = S-A6-eligible with energy, loudness and true peak; `measured` = an
energy curve but not trusted (partial, the incomplete FLAC tail, session-only); `none`.
Blends need `trusted` on both sides; a fade needs `measured` on the outgoing side; with `none`
on the outgoing side Fusion plays gapless/cut.

**Bounds.** Max overlap Subtle 4 s, Balanced 8 s, Bold 12 s. Fades 2 / 3 / 4 s. R-13: no overlap
when either song (or its played window) is < 30 s; every overlap ≤ ⅓ of either played length.

**Guards** (each rejects a candidate; nothing ever escalates):
- hard ending (the closing section quieter than body − 10 dB lasts < 1 s, or the ending is not
  visible) → no fade, no blend: the ending is preserved;
- hidden track (a ≥ 10 s run below body − 40 dB followed by sound in the second half) → no
  overlap at all;
- an intentional pause (≥ 1.5 s below body − 40 dB, then sound) inside the overlap → rejected;
- a blend must cover the tail: the outgoing level from the overlap start to C ≤ body − 6 dB;
- loudness: heard (integrated + levelling gain) difference ≤ 6 LU for a blend;
- energy continuity: the heard mix (power sum through the curves) may not dip more than 9 dB
  below the quieter of its two ends;
- predicted peak (per 100 ms: each song's true peak scaled by its local energy relative to its
  loudest point, through the gains) ≤ max(−1 dBTP, the louder song's own heard true peak) +
  0.5 dB; for a fade only when both levels are known;
- live recordings and Audio Edits get conservative bounds: at most the Subtle fade, no blend.

**Content drop (§7.2).** A blend exits as late as possible while the outgoing song is still
audible (≥ body − 30 dB) half-way from the overlap start to C. Only if that requires leaving
before the window end is content dropped, and then only audio already below body − 30 dB at the
very end of a fade-out tail. The drop must be ≤ `fusionDropCeiling` (Subtle zero; Balanced
min(5 s, 2 %); Bold min(10 s, 5 %)), and is allowed at all only when S-A6 could trim the song's
silence (`mayTrim`), its trailing silence is ≤ 15 s and it has no hidden track. A blend that
would exceed the ceiling is rejected; shorter blends, the fade, and gapless/cut follow. Every
plan records `droppedContent`, `trimmedTrailing` (all trusted silence not played, including after
an early exit) and `trimmedLeading`.

**Repeat One:** no self-transition; gapless/cut using the listener's own "Skip silence" switch.

### 20.6 Interpretations (for owner review)

1. **Fusion and silence:** with Fusion on, Fusion leaves out trusted leading and trailing silence
   at a transition under S-A6's rules and protections **even when "Skip silence" is off**. It
   never removes silence S-A6 would keep (protected, ineligible, below the minimum, above the
   maximum). The switch still governs Repeat One and non-transition playback.
2. **Unknown album continuity is protected** for S-A6 (whole album untrimmed until every
   boundary is known) and for Fusion pairs in album order. Because analysis is just-in-time,
   album tracks will rarely be trimmed until the whole edition has been analysed. Fusion content
   drops follow S-A6 eligibility, so they are equally rare on such albums. Crossfade acts only
   on known continuity (it does not need analysis).
3. **"Above the maximum"** compares the detected silence (not the trim) with 5 s / 15 s.
4. **Digital silence** is read from the energy curve (all whole 100 ms points at −120 dBFS):
   the cache does not store F0-2's per-edge digital flag. Unknown keeps the ramp.
5. **Predicted peak ≤ −1 dBTP** is applied as "no higher than −1 dBTP or the louder song's own
   peak (+0.5 dB)": modern masters peak near 0 dBTP, so the literal rule would forbid almost
   every overlap without levelling. The engine's limiter remains the backstop.
6. **Session-only analysis** (non-MP3) is never identity-verified: S-A6 does not trim it and
   Fusion uses at most a fade at its end.
7. **Audio Edits** are treated like live recordings in Fusion (at most the Subtle fade, no
   drop): the edit's end is the listener's chosen ending.
8. Gapless and cut plans at the file end use the best known duration as `outgoingExit`; the
   resolver prefers the engine's duration, then the analysis's declared length, then the
   library's whole seconds, and returns null (play as today) when none is known.

### 20.7 Tests and evidence

Targeted only (no full suite), `--concurrency=1`, logs in
`C:\Projects\Sonus\test_runs\2026-12-15-pkg7-fusion-planning\`:

| File | Tests |
|---|---|
| `test/features/player/domain/transitions/silence_window_policy_test.dart` | 24 |
| `test/features/player/domain/transitions/transition_protection_test.dart` | 17 |
| `test/features/player/domain/transitions/crossfade_planner_test.dart` | 15 |
| `test/features/player/domain/transitions/fusion_planner_test.dart` | 28 (18-row evaluation matrix + 10 guards) |
| `test/features/player/domain/transitions/transition_planner_property_test.dart` | 3 (3 × 4,000 seeded random pairs) |
| `test/features/player/application/services/transitions/transition_facts_resolver_test.dart` | 13 |

New: 100 tests. With the existing `transition_plan_test.dart` (7) and the F1-2 track analysis
tests (53) as neighbours: **160 passed, 0 failed** (`01-targeted-tests.log`). `flutter analyze`:
no issues (`02-flutter-analyze.log`).

The matrix covers hard ending, long fade-out (each personality), trailing silence, hidden track,
continuous album, live album in and out of order, short tracks, incomplete FLAC tail (fade-out
and still-loud), missing analysis on either side, loud→quiet, quiet→loud and quiet→loud with
levelling, asserting kind, overlap, exit, entry, drop and C. The property tests assert, over
random profiles: drop ≤ ceiling (zero for Subtle and for songs S-A6 may not trim), R-13, the
personality maximum, entry never after the trusted first sound, blends only with trusted
analysis, C at the curves' crossing, kinds consistent with overlap, and determinism.

### 20.8 Not done / unverified

- **Not wired:** the engine does not call the planners yet; no setting exists (S-A6 stays off by
  default); no ending record is written (D3 workstream).
- **Unverified:** every threshold in `FusionParameters` and the continuity/live heuristics are
  engineering judgements on synthetic profiles. Musical quality, clicks at window edges and
  real-library behaviour need offline renders and device listening QA (F5-4, S-A6 §2.8).
- Album continuity costs one file check and cache lookup per edition track until it is decided;
  the resolver remembers decided albums (`invalidate()` after a rescan or merge).
- No crowd-noise live detection; no gapless tag import; Repeat-All one-entry queues must be passed
  as `sameEntry` by the caller.

## 21. D3 accounting and engine transitions record

Branch `pkg7-fusion-d3` (based on `285605e0`). Owner decisions of 2026-12-15
(`SONUS_1_7_DECISIONS_D3_A6_AL5.md`, §7 binding) implemented. Local commits only:
no push, PR, merge, install or device use.

### 21.1 Rules as implemented

- **One credited track (R-1).** `PlaybackAnalyticsController` still keeps one open
  session. During an overlap the outgoing song stays current and credited until the
  native deck reports the crossover point C (`crossover` event). The Dart current index
  then moves once, and the engine's state carries a `PlaybackHandoff` for that change.
- **Handoff (R-4).** At C the outgoing session ends with `end_reason = completed`, as
  older readers expect. Its device-local ending record carries `fusionHandoff` or
  `crossfadeHandoff`, chosen from `TransitionOrigin`. It also stores `crossover_at`,
  `transition_kind`, the audible-after-credit time (overlap − C), `dropped_content_ms` and
  whether the faded tail reached the effective end.
  - A handoff is never a skip.
  - A handoff never qualifies a play by itself: qualification is still the tracker's own
    rule on credited time, against the unchanged thresholds and the original recording's
    duration.
  - Behaviour metrics count handoffs in a new additive `handoffSessionCount`, not as
    completions. Without ending records every metric is exactly as before.
- **Incoming session (R-10).** It starts at C under the existing BUG-11 rule (the song
  must be heard to progress). Its ending record stores the audio heard before C
  (`incoming_audible_before_credit_ms`).
- **Next before C (§7.1, T4 revised).** This is an ordinary skip of the outgoing song:
  `skipped` with `userSkip`.
  - Dart calls `promoteIncoming`; the deck makes the incoming song primary at once, at
    its own position, and fades the outgoing song out over 300 ms.
  - The incoming song's session starts under BUG-11.
- **Next after C** skips the incoming song.
- **Previous before C** cancels the transition: a new load, no incoming rows.
- **Previous after C** skips the incoming song and starts a new session for the outgoing
  song.
- **Seek** cancels the transition. The deck reports `transitionCancelled(seek)` and Dart
  plans again from the new position.
- **Interruptions.**
  - Pause and transient focus loss pause both decks (the bus stops), so nothing is
    credited.
  - Ducking is now a master gain on the bus, so it never disturbs transition ramps, and
    it stays credited.
  - An incoming failure, a late start (`late`, `notReady`) or an engine-side R-13 refusal
    (`rejected`) cancels the transition. The song then follows gaplessly, and Dart never
    plans that pair again.
  - If the app is killed mid-overlap, the outgoing session is `interrupted` and only the
    primary item is restorable.
- **Effective end (R-7).** The 2 s near-end rule uses `PlaybackWindow.end` when the
  window ends early. Natural completion records `naturalCompletion` in the ending record.
- **Audio Edits (R-8).** The controller records `editEnd` and `audio_edit_id` when the
  state carries an `audioEditId`; the threshold still uses the original recording's
  duration. The queue does not play Audio Edits yet, so the engine always sends null.
  T26 covers this with a fake engine.
- **Non-counting playback (R-9).** Guard tests confirm that Audio Lab and analysis never
  import the coordinator or analytics, and that only the analytics scope builds
  listening accounting.
- **Off means today (R-12).**
  - With crossfade, Fusion and skip silence off (the default), no planner is asked.
  - The native deck receives byte-identical calls, `transitionAccounting` is false, no
    ending record is written and every row is identical. T1 runs both engines side by
    side to prove it.
  - Ending records are written only for sessions played while a setting was on, or ended
    by a handoff. Recording failures go to `onError` and never block listening.
- **Frozen plans (R-14).** After `transitionStarted`, Dart sends nothing to the deck and
  the deck ignores `setNext` until C. A settings change applies from the next
  transition.
  After C, while the outgoing deck still fades out, a plan for the next pair is held back
  and applied once that deck is released (§23).

### 21.2 Planner seam (planners not written here)

`lib/features/player/domain/transitions/playback_transition_planner.dart`:

```dart
class TransitionSong {
  const TransitionSong({required this.songId, this.duration});
  final String songId;
  final Duration? duration;
}

abstract interface class PlaybackTransitionPlanner {
  Future<PlaybackWindow> windowFor(TransitionSong song, PlaybackTransitionSettings settings);
  Future<TransitionPlan?> planFor({
    required TransitionSong outgoing,
    required PlaybackWindow outgoingWindow,
    required TransitionSong incoming,
    required PlaybackWindow incomingWindow,
    required PlaybackTransitionSettings settings,
  });
}

class NoTransitionPlanner implements PlaybackTransitionPlanner { /* full windows, no plans */ }

abstract final class TransitionPlanGuard {
  static const Duration shortSong = Duration(seconds: 30);
  static String? rejection(TransitionPlan plan,
      {required PlaybackTransitionSettings settings, Duration? outgoingDuration, Duration? incomingDuration});
}
```

The engine-side hook is `PlaybackTransitions` (`lib/features/player/domain/services/playback_transitions.dart`),
which `NativeMixAudioPlayer` implements:

- `attachTransitionPlanner(planner)`
- `attachQueueDurations(durationAt)`
- `setTransitionSettings(settings)`
- `transitionAccounting`
- `windowAt(index)`
- `takeHandoff(index)`

How plans reach the deck:

- The engine asks for the plan from the current entry to the next one in play order.
  It never asks under Repeat One.
- Only overlapping plans that pass `TransitionPlanGuard` reach the deck.
- Windows are looked up before an item loads, bounded at 300 ms.
- Until the planners are merged, `NoTransitionPlanner` is attached, so no plan is ever
  sent.

### 21.3 Schema v58

The new table `playback_session_endings` is additive, empty on upgrade, device-local, and
never backed up, restored or synced.

- `playback_sessions` and the cloud `listening_session` payload are unchanged, and no
  history is backfilled.
- Primary key and foreign key: `playback_session_id` → `playback_sessions(id)`,
  `ON UPDATE/DELETE CASCADE`. Permanent deletion and a restore that replaces history
  take the records with their sessions.
- Columns:
  - `ending_kind`, `transition_kind`, `crossover_at`
  - `credited_ms`, `audible_ms`
  - `incoming_audible_before_credit_ms`, `outgoing_audible_after_credit_ms`
  - `effective_end_ms`, `outgoing_reached_effective_end`
  - `dropped_content_ms`, `trimmed_leading_ms`, `trimmed_trailing_ms`
  - `audio_edit_id`, `deck_frames`
- CHECK constraints enforce:
  - the known kinds
  - non-negative times
  - audible ≥ credited
  - handoff ⇔ `crossover_at`
  - `editEnd` ⇒ `audio_edit_id`
- Index on `ending_kind`.
- About 25 version pins moved 57 → 58, and 58 is restorable.
- `BackupCoverageContract` lists the table as `deviceLocal`. Its data-coverage label is
  new wording for owner review.

### 21.4 Engine

**Dart.**

- `MixDeckItem.window` and `setNext(next, plan:)` are additive.
- The channel sends `window` and `plan` only when present; without them every map is as
  before.
- New command: `promoteIncoming`.
- New events: `transitionStarted`, `crossover`, `transitionCancelled`.

**Kotlin.**

- `SonusMixPlayer` creates a second ExoPlayer deck on first use.
- The incoming item is armed 8 s ahead at its entry, paused, and pre-rolled
  (≥ 250 ms in its ring).
- It is scheduled about 0.6 s ahead at the bus frame of the outgoing fade start. That
  frame comes from the heard position and the bus and output latency.
- Both gain curves are scheduled at exact bus frames. The roles swap once at C, and the
  outgoing deck stops at its exit frame and is released.
- Windows use Media3 clipping, with positions kept in file time. Edge ramps play at load
  or seek and at the effective end.
- The engine re-checks R-13 against decoded durations.
- The pure timing lives in `MixTransition.kt` (JVM-tested).
- just_audio stays the default engine and is unchanged.

### 21.5 Test matrix mapping

Accounting tests run on the real stack: SQLite, tracker, controller,
`JustAudioPlaybackEngine` over `NativeMixAudioPlayer` and `SimulatedMixDeckPlatform`.

| T | Test (file: name) |
|---|---|
| T1 | d3_listening_accounting_test: `T1 / R-12 … equivalence: identical rows to the default engine, no endings` |
| T2 | `T2: A played 3:00 then handed off: completed/fusionHandoff …` |
| T3 | `T3: B skipped 10 s after C …` |
| T4 | `T4 (revised §7.1): Next before C skips A; B is primary at once …` + `regression: Next before C with credited time under the threshold …` |
| T5 | `T5: Next after C skips B; A unchanged` |
| T6 | `T6: Previous before C cancels the transition …` |
| T7 | `T7: Previous after C back to A …` |
| T8 | `T8: seek on A before C …` (also asserts the plan is sent again) |
| T9 | `T9: seek on B after C …` |
| T10 | `T10: pause 60 s during the overlap …` |
| T11 | `T11: transient focus loss during the overlap: as T10` |
| T12 | `T12: ducking during the overlap is still playing and credited …` |
| T13 | `T13 (regression): incoming decode failure …` + `regression: an overlap the engine could not start in time (or refused) …` |
| T14 | `T14 (regression): app killed during the overlap …` |
| T15 | `T15 … over random plans and commands, the credited sum never exceeds wall-clock playing time` (12 seeds) |
| T16 | `T16: an overlap into a song shorter than 30 s is refused (R-13) …` + `T16 integration …`; Kotlin `the engine refuses overlaps into short songs or above a third (R-13)` |
| T17 | `T17: an overlap above a third of a song is refused` |
| T18 | `T18: dropped content above the ceiling is refused …` |
| T19 | `T19: Repeat One: no self-transition; each pass completed` |
| T20 | `T20: Repeat All wraps last -> first with an ordinary transition` |
| T21 | `T21: shuffle plans the next entry in the actual play order` |
| T22 | `T22: a continuous album in order plays gaplessly …` |
| T23 | d3_ending_kinds_test: `T23: Audio Lab and analysis never reach the coordinator or listening accounting …` |
| T24 | d3_ending_kinds_test: `T24: only the analytics scope builds listening accounting …` |
| T25 | `T25: the next song preloaded on the second deck writes nothing …` |
| T26 | d3_ending_kinds_test: `T26: an Audio Edit of 20 s of a 3-minute song reaches its end …` (completed/`editEnd`, not qualified, `audio_edit_id`) |
| T27 | `T27: trimmed trailing silence, then the natural end …` + d3_ending_kinds_test `T27: the 2 s near-end rule uses the effective end` |
| T28 | `T28: a setting changed mid-overlap leaves the plan frozen …` |
| T29 | `T29: a duplicate merge during play …` |
| T30 | `T30: the same song queued twice …` |
| T31 | `T31: background or screen off changes nothing …` |
| T32 | `T32: a handoff session is an ordinary row an old client reads` |
| T33 | `T33: rows written before stay byte-identical after Fusion use` + playback_session_ending_schema_migration_test `T33: upgrading a populated version 57 database …` |
| Q< / Q> | `regression: qualification at an automatic handoff`: below (26 s) and above (31 s) the threshold |

Other tests added:

- `playback_session_ending_schema_migration_test` (10)
- `analytics_behavior_metrics_handoff_test` (2)
- `mix_deck_transition_channel_test` (4)
- `transition_preferences_test` (7)
- the Settings guard tests (default engine: no Crossfade/Fusion/silence; native engine:
  real saved choices)
- Kotlin `MixTransitionTest` (16): scheduling at exact frames, block-size independence,
  gains equal at C, release at exit, cancel, Next-before-C 300 ms fade, latency,
  R-13, window edges, master ducking, and map parsing

### 21.6 Settings (native engine only)

The Sound section shows Crossfade (with a length of 3, 6, 9 or 12 s), Fusion (with a
style: Subtle, Balanced or Bold; Balanced is the default) and skip silence, all off by
default. The default-engine guard now also rejects "Fusion" and "silence".

Skip silence uses the approved wording. **New wording for owner review:**

- "Crossfade" / "Each song fades into the next."
- "Crossfade length" / "How long two songs overlap." / "3 s" "6 s" "9 s" "12 s"
- "Fusion" / "Sonus chooses how each song flows into the next. When Fusion is on, it is
  used instead of crossfade."
- "Fusion style"
  - "Subtle": "Gentle transitions that never leave out any of a song."
  - "Balanced": "Smooth transitions that may leave out a few seconds at the very end of
    a song."
  - "Bold": "Bolder transitions that may leave out a little more at the end of a song."
- Data coverage: "How songs ended while crossfade, Fusion or skip silence was on".

### 21.7 Unverified (needs a device QA session)

- Audible quality of overlaps, edge ramps and the 300 ms Next-before-C fade.
- Timing on the phone:
  - The fade start is placed from ExoPlayer's heard position. Expected error is a few
    milliseconds; it is not measured.
  - Whether the ring is pre-rolled ≥ 250 ms within the 8 s arm lead on slow
    `content://` sources.
  - When C is reported relative to what is heard.
- Media3 clipping with real files: the start offset and the effective end.
- Bluetooth (A2DP latency) and Android Auto during a transition: the media session,
  notification and lock screen should flip at C exactly once.
- Two decoders open together: memory and battery.

Until the planners are merged no plan is produced, so none of this can be heard yet.

### 21.8 Verification

Logs are in `C:\Projects\Sonus\test_runs\2026-12-15-pkg7-fusion-d3\`:

- Failing-first matrix (before implementation): 3 passed, 35 failed.
- `test/features/player`, `test/features/analytics` and `test/features/shell` with
  `--concurrency=1` at 88191474: 1,824 passed, 0 failed with
  `--dart-define=SONUS_NATIVE_MIX_TRANSPLANT=true`, and 1,824 passed, 0 failed without
  it.
- Database, recovery and settings: all pass after the version pins.
- Kotlin `:app:testProdDebugUnitTest`: 157 passed, 0 failed.


## 22. F6-4..F6-6 Fusion intelligence (Development Package 9, 2026-12-16)

Branch `pkg9-fusion-intelligence` (from `70b1bb35`), local commits only. Off-device: pure Dart
rules and synthetic tests. No device, no APK, no native audio change, no schema change, no new
dependency. **Nothing here is enabled in normal builds, and nothing here has been listened to.**
The frozen QA build `7bd5c9e6` (vc 503471) does not contain this work.

### 22.1 What was built

| Piece | File (under `lib/features/player/`) | Role |
|---|---|---|
| Musical facts | `domain/transitions/musical_facts.dart` | `TrackRhythmFacts`, `TrackHarmonyFacts`, `TrackVocalFacts`: optional fields on `TrackAnalysisFacts` (`rhythm`, `harmony`, `vocals`); null = unknown |
| Flags | `domain/transitions/fusion_intelligence.dart` | `FusionIntelligence` (four switches + tunables); default all off; `FusionIntelligence.forBuild` |
| F6-4 | `domain/transitions/phrase_alignment.dart` | `PhraseAligner`: downbeat/phrase-aligned blend start with a predicted beat-offset check |
| Harmony | `domain/transitions/harmonic_compatibility.dart` | Krumhansl–Kessler key estimate, Camelot distance, chroma similarity → `compatible` / `clash` / `unknown` |
| F6-6 | `domain/transitions/vocal_activity.dart` | `VocalActivityFromLyrics` (vocal curve from synced lyrics) and `vocalOverlap` |
| Planner | `domain/transitions/fusion_planner.dart` | Guards and alignment wired after v1 selection; new `FusionChoice.alignedBlend`, rejections `harmonicClash`, `energyStep`, `vocalClash`, `notSaferThanV1`; diagnostics `alignment`, `harmony` |
| Cache → facts | `application/services/transitions/transition_analysis_mapper.dart` | `rhythmOf(row)`: cached tempo, beat grid, downbeats and phrases → `TrackRhythmFacts` |
| Wiring | `application/services/transitions/analysis_transition_planner.dart` | `FusionPlanner(intelligence: FusionIntelligence.forBuild)` |

**Flag.** `--dart-define=SONUS_FUSION_INTELLIGENCE=true` (QA builds only) turns every feature on
(`FusionIntelligence.experimental()`). Without it — every normal build, and
`tool/build-release.ps1` does not set it — Fusion is exactly v1. Phrase alignment additionally
needs cached rhythm, which exists only in builds that also set `SONUS_RHYTHM_ANALYSIS=true`
(F6 §3.5). Harmony and vocal facts have **no producer in the app yet** (§22.4), so with the flag
on those two guards are inert on device until a producer is added.

### 22.2 Rules as implemented

**Safety contract (every feature).** Intelligence runs only after v1 has decided, and only when
v1 chose a `blend`. Fades, cuts, gapless plans, protected pairs (continuous albums, live albums
in order, unknown boundaries), Repeat One, hard endings and hidden tracks are untouched, because
v1 never blends them. A guard can only reject blends; after a rejection, an alternative blend is
taken only if it is **no longer and drops no more** than v1's choice (otherwise
`notSaferThanV1`), then the v1 fade, then gapless/cut. Alignment can only start v1's blend
later with the same exit, entry, drop and trims. So no plan ever overlaps longer or drops more
than v1, and the §7.2 ceilings (Subtle trailing silence only; Balanced min(5 s, 2 %); Bold
min(10 s, 5 %)) are untouched. D3 accounting is untouched (C is still the curves' crossover of the
plan's overlap; the engine guard still checks every plan).

**F6-4 phrase alignment.** Gates (each side): tempo confidence ≥ 0.8 (owner gate), beat-grid
confidence ≥ 0.7, downbeat confidence ≥ 0.6; tempos within ±2 % (1×; no octave matching, no
time-stretch). The incoming song's first downbeat must come ≤ 4 s after its entry. The blend start
F is chosen so that downbeat lands on an outgoing downbeat, with F in [v1 start, exit − 4 s];
an outgoing **phrase** boundary (confidence ≥ 0.5, ±70 ms) is preferred, then the longest
overlap. Each candidate is checked on the two analysed beat grids over the overlap: ≥ 4 matched
beats, ≥ 90 % of beats where both grids exist matched within half a beat, predicted |offset|
median ≤ 10 ms and p95 ≤ 20 ms (the §9 numbers, applied as a prediction). Without
time-stretching, two tempos 1–2 % apart drift 5–10 ms per beat, so in practice only tempos within
a few tenths of a percent align over a 4–12 s overlap; the rest keep v1. Every passing plan is
re-checked by all v1 blend guards and the DP9 guards. Kind stays `blend` (the native engine needs
no new kind); `beatMix` is expressed as a blend with aligned times.

**Harmonic guard.** Key = best of 24 Krumhansl–Kessler profiles (Pearson) on the outgoing
song's **outro** chroma and the incoming song's **intro** chroma. A clash needs all of: both
keys clearly tonal (r ≥ 0.6), ≥ 2 steps apart on the Camelot wheel, chroma cosine ≤ 0.8, and
fact confidence ≥ 0.6. A clash caps blends at 6 s. Same key, relative key and ±1 fifth are never
a clash (tested over all 24 × 24 keys).

**Energy guard.** After C (the incoming song is current), the outgoing song heard through its
levelling gain and fade curve may not stand more than 15 dB above the incoming song, sampled per
100 ms: a loud tail burying a quiet intro. A loud intro over a faded tail is not counted (the
usual blend; the same step is heard with a fade or gapless). A first version that also counted
it rejected the canonical fade-out blend and was dropped before commit.

**Vocal guard (F6-6).** With both vocal curves known at confidence ≥ 0.6: the overlap may hold at
most 1.5 s where both likelihoods exceed 0.6 (§9's Balanced number, applied to every
personality); otherwise the blend is rejected. Unknown is "no effect", never "no vocals".

**F6-5 EQ bass-swap: not implemented.** It needs per-deck EQ automation in the native mixer
(an audio change). No plan field was added: a field the engine ignores would mislead.

### 22.3 Other change: levelling gain through the planner seam (default behaviour)

`AnalysisTransitionPlanner._refOf` built `TransitionTrackRef` without `playbackGainDb`, so with
volume levelling on, Fusion's loudness gap, mix-dip and peak checks used un-levelled levels.
Now `TransitionSong.gainDb` carries the engine's known gain (null while it is looked up, planned
as 0 dB as before); the native player fills it in, and re-plans when a gain it planned without
arrives or the levelling mode changes (never during an overlap, R-14; an unchanged plan is not
sent again). **This changes default Fusion output when levelling is on**: e.g. a −14 LUFS fade-out
into a −28 LUFS song plays a fade without levelling and a blend with +14 dB levelling
(`transition_gain_seam_test.dart`). With levelling off nothing changes. Session-only analysis,
Keep silence and Audio Edits are not known to the native player and still pass their defaults.
Failing first: 5 of 6 new tests failed without the fix (`00-gain-seam-failing-first.log`).

### 22.4 What each feature needs from analysis

| Feature | Needs | Available today |
|---|---|---|
| F6-4 | Tempo + confidence, beat grid + confidence, downbeats + confidence, phrases | Cached (v55 reserved columns) **only** with `SONUS_RHYTHM_ANALYSIS=true`; mapped by `TransitionAnalysisMapper.rhythmOf` |
| Harmony | 12-bin chroma of each song's intro and outro + confidence | Computed during analysis (`OnsetFeatures.chroma`, 10/s) but **not cached**; no column. A producer would summarise it into a few dozen bytes per song (would need a cache field) |
| Energy | F0-2 energy curve, levelling gain | Yes (and the gain now reaches the planner, §22.3) |
| Vocals | Vocal-likelihood curve + confidence | No analysis measures voice (mono 11 kHz onset features cannot separate it). `VocalActivityFromLyrics` derives one from synced lyrics; the resolver does not read lyrics yet. The reserved `vocal_likelihood` column stays NULL |

### 22.5 Measured (synthetic only)

- Property test (3,000 seeded random pairs, random flags and facts; half general, half
  blend-prone): no plan exceeded a ceiling, overlapped longer or dropped more than v1, changed a
  non-blend v1 plan, overlapped a hard ending, hidden track or protected pair, or failed the
  engine guard; deterministic. Choices: conservative 729, fade 1,519, blend 399, aligned blend
  123, protected 178, Repeat One 52; 144 plans shortened against v1.
- v1 audit (3,000 pairs): every dropped span was below body − 30 dB and ended at the last sound;
  no hard ending, hidden track or protected pair was overlapped. No v1 defect was found.
- Alignment evaluation (`fusion_alignment_evaluation_test.dart`: 13 rendered pairs, analysed by
  the real F6 analysis, read back through the cache mappers, scored against the render's
  labels):

| Pair | Decision | Overlap | True offset median / p95 | Bars truly aligned |
|---|---|---|---|---|
| rock 124 → rock 124 | aligned | 7.7 s | 4.3 / 4.3 ms | yes |
| rock 140 → rock 140 | aligned | 6.1 s | 3.6 / 3.6 ms | yes |
| rock 124, 8-bar sections → rock 124 | aligned on a phrase | 7.5 s | 5.3 / 5.3 ms | yes |
| swing 110 → swing 110 | aligned | 8.0 s | 2.5 / 2.5 ms | yes |
| rock 124 → rock 124.3 (0.25 %) | aligned | 7.5 s | 6.9 / 15.1 ms | yes |
| rock 96 → rock 96 | refused (confidence) | – | – | – |
| rock 120 → 122 (1.7 %) | refused (confidence) | – | – | – |
| rock 120 → 126 (5 %) | refused (tempo) | – | – | – |
| rock → syncopated (no downbeats) | refused (confidence) | – | – | – |
| rock → waltz (3/4) | refused (confidence) | – | – | – |
| rock drift ±3 % → rock | refused (beats drift) | – | – | – |
| rock, noise 6 dB → rock | refused (confidence) | – | – | – |
| click → click (unaccented) | refused (confidence) | – | – | – |

  5 of 13 aligned, all within the §9 numbers against the labels and on a true bar; no mismatched
  tempo or 3/4 pair aligned. The "true offset" is between the labelled beat times, not a
  rendered mix: it excludes engine scheduling, decoder latency and the mixer.

### 22.6 Tests and evidence

Logs in `C:\Projects\Sonus\test_runs\2026-12-16-pkg9-fusion-intelligence\`. New tests (59):

| File | Tests |
|---|---|
| `test/features/player/domain/transitions/phrase_alignment_test.dart` | 14 |
| `test/features/player/domain/transitions/harmonic_compatibility_test.dart` | 9 |
| `test/features/player/domain/transitions/vocal_activity_test.dart` | 5 |
| `test/features/player/domain/transitions/fusion_intelligence_test.dart` | 18 (off = v1 over 49 profile pairs × 3 personalities, with and without facts; each feature) |
| `test/features/player/domain/transitions/fusion_intelligence_property_test.dart` | 2 (v1 audit; intelligence invariants) |
| `test/features/player/domain/transitions/fusion_alignment_evaluation_test.dart` | 1 (the §22.5 table; `--dart-define=F6_REPORT=true` prints it) |
| `test/features/player/application/services/transitions/transition_rhythm_mapper_test.dart` | 4 |
| `test/features/player/application/services/transitions/transition_gain_seam_test.dart` | 3 |
| `test/features/player/data/engines/native_mix/transition_levelling_gain_test.dart` | 3 |

- New and changed files (with the v1 `fusion_planner_test.dart` and
  `transition_planner_property_test.dart`): 90 passed, 0 failed, three consecutive runs
  (`06-stability-run-{1,2,3}.log`).
- `test/features/player`, `test/core/audio` and `test/features/analytics` with
  `--concurrency=1`: **1,941 passed, 0 failed** (`05-regression-player-audio-analytics.log`);
  the D3 accounting tests are among them, unchanged. The levelling fix alone, before the rest:
  engines, transitions, analytics and F4 tests 817 passed (`02-gain-fix-engine-analytics.log`).
- `flutter analyze`: no issues (`07-flutter-analyze.log`). `dart format`: the files of this
  package are formatted (`03-dart-format.log` lists 38 older files outside it).

### 22.7 Needs the device and listening (F6-7 stays a gate)

- **Everything musical.** Whether aligned blends sound intentional, whether a 6 s cap on a key
  clash helps, whether the energy and vocal guards remove bad transitions or good ones: F6-7
  (§9 Layer 2), per feature, against v1. Each stays off unless it raises its category's median
  and adds no rating-1 case.
- **§9 beat-alignment metric on the rendered mix** (median ≤ 10 ms, p95 ≤ 20 ms): needs the
  native engine to start the overlap at F with sample accuracy; scheduling and decoder latency
  are unmeasured.
- **Real-music calibration** of every gate (rhythm confidences, key correlation, energy 15 dB,
  vocal 0.6 / 1.5 s) on the owner's library (F6 §8 Q4–Q5).
- **Levelling gain re-plan** (§22.3) on device: that the second plan replaces the first before
  the overlap, and never during one.
- **Not built:** F6-5 bass-swap (native EQ automation); harmony and vocal producers (cache field
  for chroma; lyrics in the resolver); no setting or UI exposes any of this.

## 23. Back-to-back transitions fix (Development Package 11, 2026-12-16)

**Finding (device, reproduced twice).** With Crossfade or Fusion on, every second transition
in continuous playback played gaplessly with no overlap and no log. Dart sends the plan for
the next pair right after C (R-14). At that point the crossed transition still exists until its
outgoing deck finishes the fade (overlap − crossover later). `SonusMixPlayer.setNext` accepted
a plan only with no transition, so the plan fell through to the gapless append. Dart does not
send it again.

**Fix (Kotlin only).**
- `NextRequestGate` (pure, JVM-tested) decides each `setNext`:
  - *ignore*: the overlap is scheduled and C is not reached yet (R-14, unchanged);
  - *arm*: there is no transition, or only a pending one (unchanged);
  - *gapless*: there is no plan (unchanged);
  - *defer*: there is a plan and a crossed transition.
- On *defer*, the item is still appended gaplessly as the safe fallback, and the request is
  held. When the outgoing deck is released (end of the fade, or a seek after C), the request is
  applied again through `setNext`. This removes the appended item and arms the overlap on the
  freed deck. The request is applied only if the same item is still current.
- A held request is dropped by:
  - a load, including Next during the tail, which reloads;
  - stop or release;
  - a repeat-one change;
  - any newer `setNext`;
  - a gapless advance to another item.
- A seek after C keeps it: Dart sends nothing new after a seek of the current item, and the plan
  is in file time. If the seek passes the fade start, the re-armed plan is cancelled as `late`,
  and the pair plays gaplessly, as for any late plan.
- New QA log lines (tag `SonusTransition`, main thread): `defer reason=outgoingFading …` and
  `rearm …`.
- Tests: `NextRequestGateTest` (JVM). The deferral test fails with the old decision.
- Device QA still needed: three or more back-to-back crossfades and Fusion transitions, each
  showing `defer` → `rearm` → `start`.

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

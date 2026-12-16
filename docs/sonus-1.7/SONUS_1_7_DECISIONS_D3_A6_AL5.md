# Sonus 1.7 — Decision document: D3, A6 and AL5

Prepared 2026-12-14 against `app-update-1.7-audio-lab` at `0407554c` (batched regression
12,429 passed / 47 skipped / 0 failed).

> **Owner decision, 2026-12-15: approved with revisions. §7 is binding and overrides anything
> below that it contradicts.** In particular, Next before C is an ordinary skip of the
> outgoing song (not Q5's recommendation), and the Fusion content-drop limits are the
> conservative ones in §7.2, not §1.4's.

This document supersedes the open questions in `SONUS_1_7_IMPLEMENTATION_PLAN.md` §4.6
(Q1–Q5) by answering each with a recommendation. It keeps the §4.3 rules A1–A11. The new
silence policy is called **S-A6** here so it is not confused with §4.3 rule A6.

Contents:
1. D3: Fusion listening accounting (recommended specification)
2. A6: automatic silence handling (recommended specification)
3. AL5: AutoLyrics labels and states (exact wording)
4. Alternatives and trade-offs
5. Decisions that are genuinely yours
6. What each approval unblocks

---

## 0. Facts this proposal is built on (current code, unchanged)

| Fact | Where |
|---|---|
| A play qualifies at **30 s** of listening; a track shorter than 30 s needs half its length, at least 5 s and never more than its length | `listening_qualification_policy.dart` |
| Listening time is **wall-clock time while playing**. Seeking adds nothing; paused, loading and buffering time add nothing | `listening_session_tracker.dart` (`playingSince` accumulation) |
| **One open session at a time**; a new session needs the old one ended | `listening_session_tracker.dart` |
| A change of entry ends the session: `skipNext`/`skipPrevious`/`skipToIndex` → `skipped`; `automatic`/`repeated` → `completed`; otherwise `completed` if the track had ended or was within **2 s** of its end, else `skipped` | `playback_analytics_controller.dart` `_endReasonForTrackChange`, `_wasNearTrackEnd` |
| The next session starts only when the new entry's audio is **heard to progress** (BUG-11): a preloaded or failing file leaves nothing | `playback_analytics_controller.dart` `_awaitingProgress` |
| Charts, Pulse and history read **qualified plays** and sessions; skip metrics count `end_reason = skipped` | `analytics_behavior_metrics_service.dart` |
| `end_reason` has a fixed set guarded by a CHECK, and older clients' readers fail on an unknown value | `analytics_schema.dart`, `playback_session_row_mapper.dart` |
| Today **no playback overlaps**. Both engines (just_audio default, native mix opt-in) play gapless; Fusion (F5) and crossfade (F4-2) are not built | plan §13–§17 |
| Silence detection exists (F0-2) and is **detection only**. A boundary is trusted only on a `complete`, `silence_trusted` analysis row | `SONUS_1_7_F0_2_ANALYSIS_CORE.md` §3.1, plan §14 |
| AutoLyrics states: `none`, `pending`, `generated`, `withheld`, `failed`, `skippedInstrumental`; methods `alignment` (tier 2) and `transcription` (tier 1) | `auto_lyrics_status.dart` |
| Lyrics sources: `user`, `provider`, `embedded`, `sidecarLrc`, `sidecarTxt`, `generated` | `lyrics_provenance.dart` |

---

## 1. D3 — Fusion listening accounting

### 1.1 Principles, and how each is guaranteed

| Principle (owner) | Guarantee in this specification |
|---|---|
| Real, meaningful listening counts | Credited time is real wall-clock playing time of the primary track; the existing 30 s / short-track thresholds apply unchanged (R-2, R-3) |
| Fusion never creates artificial streams | Exactly one track is credited at any instant, so credited time can never exceed wall-clock time. No overlapping sessions, no extra qualified plays (R-1) |
| An automatic Fusion transition is never a skip | A Fusion or crossfade handoff ends the outgoing session as `completed` (legacy) with `ending_kind = fusionHandoff` (R-4) |
| Chart history and qualification stay reliable | Thresholds unchanged; history is never rewritten; the cloud payload is unchanged; with Fusion off, behaviour is byte-identical to today (R-11, R-12) |
| Previews, analysis and silent preloading never count | They write nothing; a session starts only when a track becomes primary and is heard to progress (R-9, R-10) |

### 1.2 Rules (R-1 … R-14)

R-1 to R-11 restate §4.3 A1–A11 with the open questions answered; R-12 to R-14 are new.

| # | Rule |
|---|---|
| **R-1 One credited track** | At every instant at most one track is credited: the **primary track** (shown by Now Playing, the lock screen, Android Auto, lyrics and restoration). During an overlap, credit and the primary flip together at the plan's **crossover point C**, the first instant the incoming track's gain reaches the outgoing track's gain, computed from both fade curves. No two sessions are ever open together. |
| **R-2 Qualification unchanged** | A play qualifies on **credited time only**, against the existing thresholds (30 s, or the short-track rule), computed from the **original recording's** duration. The incoming track's audio before C and the outgoing track's audio after C are not credited. This undercounts by at most half an overlap and never inflates. |
| **R-3 Credit is real playing time** | Credited time is wall-clock time while the primary deck is actually playing, as today. Seeking, pause, buffering, focus loss and silence that is skipped add nothing. |
| **R-4 Handoff is not a skip** | When a planned transition passes C with no user command, the outgoing session ends with `end_reason = completed` (the existing value) and a local ending record (§1.5) with `ending_kind = fusionHandoff` (or `crossfadeHandoff` when Fusion is off and crossfade is on). It is **not** counted as a skip and **not** counted as a natural completion where completion matters (completion metrics read `ending_kind`). |
| **R-5 User commands stay skips** | Next, Previous to another entry, tapping another entry, or a queue edit that removes the current entry ends the credited session with `skipped`, exactly as today, except for the in-overlap cases in §1.3, which are defined there. |
| **R-6 Early automatic endings are limited and recorded** | Fusion may end a track before its effective end only within the content limit in §1.4 (S-A6 governs silence; Fusion governs any musical content dropped). The amount dropped is recorded as `dropped_content_ms`. A planned transition that would drop more is downgraded to a shorter overlap, a fade at the effective end, or gapless. |
| **R-7 Silence handling** | Trimmed silence is never played and never credited. Natural completion and the 2 s near-end rule are judged against the **effective end** (S-A6 §2.6). |
| **R-8 Audio Edits** | Credit goes to the edit's song. The threshold uses the original recording's duration, so an edit cannot lower the bar. Reaching the edit's chosen end is `ending_kind = editEnd`. |
| **R-9 Non-counting playback writes nothing** | Song Highlight replays, editor scrubbing and auditioning, pair-transition previews, analysis decoding, debug harnesses and **silent preloading** of the next deck create no session, segment, qualified play or listening time. The engine tags them `countingMode: none`. |
| **R-10 Session start** | A session starts when a track becomes primary **and** its audio is heard to progress (existing BUG-11 rule). For a Fusion transition that instant is C, so a track never starts a session while it is only fading in. |
| **R-11 History is immutable** | Existing sessions, segments and qualified plays are never rewritten or reinterpreted. Sessions without an ending record keep their legacy meaning. The cloud `listening_session` payload is unchanged in 1.7. |
| **R-12 Fusion off = today** | With Fusion and crossfade off (the default), every code path produces exactly the rows produced today. Guarded by an equivalence test over the existing analytics suite. |
| **R-13 Short tracks are never overlapped** | The planner never overlaps more than **⅓ of either track**, and never overlaps a track shorter than **30 s** (it uses gapless or cut). So no short track can lose a meaningful share of its credit. |
| **R-14 Frozen plans** | Once an overlap has started, its plan (C, curves, end) is frozen. Settings, metadata or analysis changes apply from the next transition. |

### 1.3 Scenario rules

| Scenario | Rule |
|---|---|
| **Two songs audible together** | Only the primary is credited (R-1). Audible-but-uncredited time is stored in the ending record for diagnostics only. |
| **Fade-out / fade-in** | Credit flips at C. Outgoing: session ends at C, `completed` + `fusionHandoff`; `outgoing_reached_effective_end` records whether its faded tail then played to the end. Incoming: its session starts at C (R-10). |
| **Minimum audible duration / qualification** | Unchanged thresholds on credited time (R-2). An incoming track that is skipped before C never had a session, so it writes nothing. |
| **Automatic early ending** | Allowed only within §1.4's limits; recorded as `dropped_content_ms`; still `completed` + `fusionHandoff`, never a skip. |
| **Manual Next, before C** (during an overlap) | **Recommended (Q5):** completes the transition at once. The outgoing session ends `completed` + `fusionHandoff` (its automatic ending had already begun); the incoming becomes primary immediately at its current position and starts its session; the outgoing deck fades out over 300 ms. A second Next skips the incoming track normally. |
| **Manual Next, after C** | The incoming track is primary, so Next is an ordinary skip of the incoming track (`skipped`). The outgoing deck, already ended at C, is released with a 300 ms fade. |
| **Manual Next, no overlap** | Exactly as today. |
| **Previous, before C** | Cancels the transition: the incoming deck is released silently (no record). Previous then applies to the outgoing track exactly as today (restart within the same session, or move to the earlier entry as `skipped`). |
| **Previous, after C** | Applies to the incoming (now primary) track as today. If it returns to the outgoing track, that is a **new** session for it; its earlier session stays `completed` + `fusionHandoff`. |
| **Choosing another entry** during an overlap | Ends the primary's session as `skipped`; both decks are released. |
| **Seeking during a transition** | Seeking the primary cancels the transition. Before C: the incoming deck is released (no record) and the outgoing continues from the new position; a new plan is made. After C: the outgoing deck is released at once (its session already ended at C) and the incoming continues from the new position. Seeking never adds credit. |
| **Interrupted or cancelled transition** | Pause, transient focus loss or noisy-audio pause freezes both decks and stops credit. On resume the transition continues from the frozen point. If the incoming file fails to load or decode, the transition is cancelled: the outgoing track plays to its effective end and the next entry follows gapless, with today's `automatic` → `completed`. |
| **Repeat One** | No self-transition: the loop is gapless and each pass is a new session ending `completed`, as today. |
| **Repeat All** | Last → first is an ordinary transition. A one-entry queue behaves like Repeat One. |
| **Shuffle** | Transitions are planned to the next entry in the actual play order. Album-continuity protection applies only when the two tracks are adjacent in that order. |
| **Background playback** | Identical: credit is playing time whether the screen is on or off. |
| **Audio focus loss** | Ducking: still playing, still credited. Transient loss: paused (no credit) and resumed. Permanent loss: paused (no credit); the session stays open as it does today and ends by the normal rules. |
| **Playback restoration** | Only the primary track and its position are restored. An unfinished overlap is not restored: the incoming deck is discarded and writes nothing. If the app is closed during an overlap, the primary's open session ends `interrupted` as today. |
| **Transition timing changes** | A plan is frozen once its overlap starts (R-14). A Fusion setting changed mid-overlap applies from the next transition. |
| **Metadata changes** | The session keeps the `song_id` it started with; merges remap it through the existing merge path. The threshold uses the duration at session start. |
| **Album-continuity protection** | Protected pairs always play gapless (no overlap, no trimming), so their accounting is exactly today's `automatic` → `completed`. |
| **Previews, analysis, preloading** | Write nothing (R-9). |

### 1.4 Limit on musical content dropped by Fusion

| Personality | May drop at the outgoing track's end |
|---|---|
| Subtle | Nothing beyond trusted trailing silence |
| Balanced | A low-energy fade-out tail, at most **10 s** and at most **5 %** of the track |
| Bold | Up to a phrase boundary, at most **20 s** and at most **10 %** of the track |

The incoming track is never started later than its trusted leading silence. Any plan exceeding
the limit is downgraded. `dropped_content_ms` is recorded for every handoff.

### 1.5 Local ending record (as §4.5, with Q4 answered)

`playback_session_endings` (new table; local; written once when both decks are released):
`playback_session_id` (PK, FK, cascade), `ending_kind`, `transition_kind`, `crossover_at`,
`credited_ms`, `audible_ms`, `incoming_audible_before_credit_ms`,
`outgoing_audible_after_credit_ms`, `effective_end_ms`, `outgoing_reached_effective_end`,
`dropped_content_ms`, `trimmed_leading_ms`, `trimmed_trailing_ms`, `audio_edit_id`, `deck_frames`.

`ending_kind` ∈ `naturalCompletion`, `fusionHandoff`, `crossfadeHandoff`, `userSkip`, `editEnd`,
`stopped`, `interrupted`, `failed`.

**Recommended (Q4): device-local**, excluded from backup and sync in 1.7, like other
diagnostics. It is an additive migration (new table only); `playback_sessions` is unchanged.

### 1.6 Answers to the open questions (recommendations)

| Q | Recommendation |
|---|---|
| Q1 `end_reason` for a handoff | **`completed`** (existing value) with the precise kind in the local ending record. No CHECK rebuild and no cloud change in 1.7. |
| Q2 Accept the undercount | **Yes.** At most half an overlap (≤ 4 s Balanced, ≤ 6 s Bold); never inflates. |
| Q3 Audio Edits under 30 s | **Cannot qualify** (threshold from the original recording). An excerpt is not a play of the song. |
| Q4 Ending records in backups | **Device-local** in 1.7. |
| Q5 Next before C | **Complete the transition at once** (§1.3). |

### 1.7 Test matrix (written as tests before any implementation)

Each row asserts: sessions written, `end_reason`, `ending_kind`, credited time, qualified play
(yes/no), skip count and listening total. "Blend 8 s" means an 8 s overlap with C at 4 s.

| # | Case | Expected |
|---|---|---|
| T1 | Fusion off, full play A → B | Identical rows to today (R-12 equivalence, whole analytics suite) |
| T2 | Blend 8 s, A played 3:00 then handoff | A: `completed`/`fusionHandoff`, credited to C, qualified; B: session from C |
| T3 | Same, B skipped 10 s after C | B: `skipped`, 10 s, not qualified, skip count +1; A unchanged |
| T4 | Next before C | **Revised (§7.1):** A: `skipped`/`userSkip`; B primary at once; skip count +1; A qualified only if its credited time met the threshold |
| T5 | Next after C | B: `skipped`; A unchanged |
| T6 | Previous before C | Transition cancelled; no B rows; A per today's Previous |
| T7 | Previous after C, back to A | B: `skipped`; A: new session |
| T8 | Seek on A before C | No B rows; A continues; credit excludes the seek |
| T9 | Seek on B after C | A already ended at C; B continues |
| T10 | Pause during overlap 60 s, resume | No credit during pause; transition resumes; sums = playing time |
| T11 | Transient focus loss during overlap | As T10 |
| T12 | Ducking during overlap | Credited (still playing) |
| T13 | Incoming decode failure | No B rows from the failed deck; A plays to its end `completed`; next entry gapless |
| T14 | App killed during overlap, restore | Primary restored at position; open session `interrupted`; no incoming rows |
| T15 | Credited sum invariant | Over random plans: Σ credited ≤ wall-clock playing time, always |
| T16 | Short track (< 30 s) next | No overlap planned; gapless; today's rows |
| T17 | Overlap cap ⅓ | Planner never exceeds ⅓ of either track |
| T18 | Dropped-content limit | Plans exceeding §1.4 are downgraded; `dropped_content_ms` recorded |
| T19 | Repeat One | No self-transition; each pass `completed` |
| T20 | Repeat All wrap | Ordinary transition |
| T21 | Shuffle with album tracks | Protection only when adjacent in play order |
| T22 | Continuous album in order | Gapless; no ending record overlap fields; today's rows |
| T23 | Highlight loop 5 min | No rows at all |
| T24 | Editor scrub, pair preview, analysis decode | No rows |
| T25 | Silent preload of next deck | No rows until C |
| T26 | Audio Edit 20 s of a 3 min song | Not qualified; `editEnd` |
| T27 | Trimmed trailing silence then natural end | `naturalCompletion`; 2 s rule against effective end |
| T28 | Setting changed mid-overlap | Plan frozen; new setting from the next transition |
| T29 | Metadata edit / merge during play | Session keeps `song_id`; merge remaps as today |
| T30 | Same song queued twice, transition between entries | Two sessions (BUG-11), handoff rules apply |
| T31 | Background, screen off | Same rows as T2 |
| T32 | Old client reading synced sessions | No unknown `end_reason`; reader unaffected |
| T33 | History immutability | Pre-existing rows byte-identical after migration and use |

After the tests: the full analytics regression, then a device QA session comparing counts for a
scripted listening session with Fusion off and on.

---

## 2. A6 — Automatic silence handling (S-A6)

### 2.1 Principles

1. **Files are never modified.** Silence handling is a playback window (start offset and end
   point) applied by the engine; the recording, its tags and its identity are untouched.
2. **Only trusted analysis is acted on.** Anything incomplete, stale or uncertain plays in full.
3. **Intentional pauses and album continuity are preserved.**
4. **It can be turned off**, and is **off by default** until device QA (recommended).
5. **No audible cuts, clicks or early endings.**
6. **Fusion obeys the same rules** and cannot trim more silence than S-A6 allows.

### 2.2 Detection (existing F0-2, unchanged)

- 10 ms windows of the mono analysis stream.
- Threshold `clamp(reference − 45 dB, −90 dBFS, −60 dBFS)`; a window is sound if its RMS
  reaches the threshold **or** its peak reaches threshold + 20 dB (a lone click is sound).
- Fades count as sound until they fall below the threshold, so they are kept.
- Internal gaps are never boundaries and are never trimmed.
- Missing audio is never silence (`trailing_silence_unknown`).

### 2.3 Eligibility (all must hold, else the full file plays)

| Requirement | Reason |
|---|---|
| A cached analysis row with `status = complete` and `silence_trusted = 1` | Only trusted boundaries |
| `analysis_version` = current, signature version current | No stale result |
| The file's size and modification time unchanged since its scan; full hash matches when known | The analysis belongs to these exact bytes |
| Decoded duration within **1 %** (and at most 1 s) of the declared duration | No truncated or mis-decoded file |
| No reliability flag (mono cancellation, timestamp gaps, unknown end) | Uncertain material is protected |
| The track is at least **30 s** long | Interludes and short pieces are left alone |
| The track is not protected (§2.5) | Intentional pauses and continuity |

### 2.4 Thresholds and limits

| Parameter | Leading | Trailing |
|---|---|---|
| Minimum detected silence to act | **0.5 s** | **1.0 s** |
| Margin kept before / after the sound boundary | **0.2 s** before the first sound | **0.5 s** after the last sound (decay and reverb) |
| Maximum trim | **5 s** | **15 s** |
| Detected silence above the maximum | **Trim nothing** (treated as intentional or unusual) | **Trim nothing** |
| Ramp at the new edge | 5 ms fade-in when the trimmed region was not digital silence | 20 ms fade-out when not digital silence |

So the new start is `max(0, firstSound − 0.2 s)` and the new end is
`min(fileEnd, lastSound + 0.5 s)`; both are only applied if the silence they remove meets the
minimum and does not exceed the maximum.

### 2.5 Protection (never trimmed)

- **Continuous albums**: any album (same album and edition) with at least one consecutive pair
  whose tail or head has sound across the boundary, or that carries gapless metadata. **All**
  tracks of a protected album are exempt in 1.7, in any play order.
- **Live albums** (album or track title marked live, or detected continuous crowd noise at the
  boundaries).
- **Hidden tracks**: a long internal gap followed by sound is internal, so it is never trimmed;
  a trailing silence beyond 15 s is not trimmed at all.
- **User exemptions**: a per-song and per-album "Keep silence" option (later UI ticket; the
  data field is part of this policy).
- **Audio Edits**: the edit's own start and end are used; S-A6 never trims inside an edit.

### 2.6 Effects elsewhere

- **Timeline:** positions stay in the original file's time, so lyrics, Highlights and edits stay
  aligned. Playback starts at the new start; reaching the new end is a natural completion.
- **Accounting:** trimmed silence is never played or credited; natural completion and the 2 s
  near-end rule use the effective end; the qualification threshold uses the original duration
  (R-2, R-7).
- **Fusion:** plans use the same effective start and end and the same eligibility and
  protection. Fusion may not remove silence S-A6 would keep. Musical content beyond silence is
  governed by §1.4, not by S-A6.
- **Fallback:** if anything is ineligible, unknown, or the analysis is still running, the track
  plays in full exactly as today. Analysis is never waited on.

### 2.7 Settings (Settings → Audio & Playback)

- **Skip silence at the start and end of songs** — one switch, **off by default**.
  Subtitle: "Only where Sonus has fully checked the song. Albums that play continuously are never
  changed. Your files aren't modified."
- Both stored fields (`trimLeadingSilence`, `trimTrailingSilence`) follow the one switch in 1.7.

### 2.8 Tests and QA

Synthetic fixtures for every row of §2.3–§2.5 (eligible, each ineligibility, below minimum,
above maximum, margins, ramps, protected albums, hidden track, edit), a guard test that the
setting is absent until approved, and device QA listening to 20 real tracks for clicks and early
endings.

---

## 3. AL5 — AutoLyrics labels and states

### 3.1 Wording principles

- Never imply generated text is verified or accurate.
- Distinguish **generated words** (transcription) from **generated timing on existing words**
  (alignment): the second does not use "AI-generated".
- One short label, shown where lyrics are shown; details behind a tap.
- The listener's own edits become theirs: no generated label, portable, never overwritten.
- Provider, embedded and file lyrics keep their provenance and priority; AutoLyrics never
  labels or replaces them.

### 3.2 States and exact wording

| State (data) | Where | Label / text | Actions |
|---|---|---|---|
| Generating (`pending`, running) | Lyrics page, empty area | **Generating lyrics…** · subtitle "This happens on your device and can take a few minutes." | **Cancel** |
| Queued (`pending`, waiting for charging and idle) | Lyrics page | **Waiting to generate lyrics** · "Sonus makes lyrics while your phone is charging and idle." | **Generate now**, **Cancel** |
| Draft lyrics available (`generated`, `transcription`) | Label above the lyrics | **AI-generated · May contain errors** | Edit, Regenerate, Remove |
| Synchronized lyrics ready (`generated`, `alignment`, all lines timed) | Label above the lyrics | **Auto-synced · Timing may be off** | Adjust timing, Regenerate timing, Remove timing |
| Synchronized, some lines untimed (`alignment`, `lines_timed < lines_total`) | Label | **Auto-synced · Some lines aren't timed** | as above |
| Draft and timed (`transcription` with timing) | Label | **AI-generated · May contain errors** (the stronger caveat wins) | as draft |
| Low confidence (`withheld`) | Lyrics page empty state | **Couldn't make reliable lyrics for this song** · "Sonus didn't keep them because they were likely to be wrong." | Add lyrics, Import from file |
| No singing (`skippedInstrumental`) | Empty state | **No singing detected** | Add lyrics |
| Transcription failed (`failed`) | Empty state | **Couldn't generate lyrics** · reason line (below) | **Try again**, Add lyrics |
| Regeneration available | Overflow menu on generated lyrics only | **Regenerate lyrics** (draft) / **Regenerate timing** (alignment). Confirmation: "Replace these generated lyrics? This can't be undone." | |
| User-edited | No label (now the listener's lyrics) | none | as any user lyrics |

Failure reason lines: "The song's file couldn't be read." · "There wasn't enough room on your
device." · "The lyrics model isn't downloaded." · "Generating was stopped." · Generic: "Something
went wrong."

### 3.3 The explanation sheet (tap on the label)

> **About these lyrics**
> Sonus made these on your device using speech recognition. They can contain wrong words or
> timing. They stay on this device and aren't included in backups or sync. If you edit them,
> they become your lyrics and are kept with your library.

For alignment, the first sentence is: "Sonus timed these lyrics on your device by listening to
the song. The words are your existing lyrics; the timing can be off."

### 3.4 Placement and accessibility

- The label is a single line in the label-small text style, secondary colour, with an
  `auto_awesome` icon for AI-generated and a `schedule` icon for auto-synced; it is part of the
  lyrics scroll content, not a banner, and never shown in Now Playing's compact lyrics preview.
- Screen-reader label: the full text, plus "Double tap for details".
- Contrast: secondary text meets 4.5:1 against both lyrics backgrounds (verified in the render
  tests); no meaning carried by colour or icon alone.

### 3.5 Provenance rules (unchanged, restated)

- Order of preference: user → provider → embedded → sidecar → generated.
- Generated lyrics are device-local; user-corrected generated lyrics are the user's and portable.
- Deliberately cleared lyrics are respected: AutoLyrics never refills them.
- Regeneration is only offered for lyrics whose source is still `generated`.

---

## 4. Alternatives and trade-offs

| Area | Recommended | Alternative | Trade-off |
|---|---|---|---|
| Overlap credit | Dominance at C (one credited track) | Power-weighted split, or both tracks credited | Split is "fair" but needs fractional concurrent sessions; crediting both double-counts listening totals |
| Handoff `end_reason` | `completed` + local `ending_kind` | New `fusionHandoff` value | New value needs a table rebuild, a cloud capability and breaks older readers |
| Next before C | Complete the transition | Treat as skip of the outgoing | Skip would count a skip for a track already ending automatically |
| Dropped content | Small per-personality limits | Silence only for every personality | Safer still, but Balanced/Bold transitions sound less like a mix |
| Ending records | Device-local | In backups | Portable diagnostics, but a new backup schema surface |
| Silence default | Off | On | On gives the benefit to everyone, before any device listening QA |
| Silence above maximum | Trim nothing | Trim up to the maximum | Partial trimming of an unusual silence is a guess about intent |
| Protected albums | Whole album exempt | Only exempt adjacent in-order pairs | Finer, but more complex and easier to get wrong |
| AL5 alignment label | "Auto-synced · Timing may be off" | "AI-generated · May contain errors" everywhere | One label is simpler but wrongly suggests existing trusted words are machine-made |

---

## 5. Decisions that are genuinely yours

1. **Approve D3** (§1), including Q1–Q5 as recommended in §1.6.
2. **The Fusion content-drop limits** (§1.4), or silence-only for every personality in 1.7.
3. **Approve S-A6** (§2) with silence handling **off by default**, or on by default.
4. **Approve AL5 wording** (§3.2–§3.3), including "Auto-synced · Timing may be off" for
   alignment.
5. **Where the `small.en` model file is hosted** for the on-demand download (O9): Hugging Face
   directly (free; rate limits, third-party, sees users' IP addresses) or self-hosted (stable and
   private; possibly a recurring cost). See `SONUS_1_7_AUTOLYRICS_LICENSING.md` §5. The licence
   check itself is complete: everything is MIT, and only notices are required.

Everything else in this document is engineering detail that follows from these.

## 6. What each approval unblocks

| Approval | Unblocks |
|---|---|
| D3 | The test matrix T1–T33 first, then the ending-record migration (additive), the analytics changes, **F4-2** conventional crossfade and gapless toggle, and **F5** Fusion planner and engine transitions |
| S-A6 | **F4-3** silence handling in the engine, its setting, and Fusion's use of effective boundaries |
| AL5 | The AutoLyrics label, states and explanation sheet in the lyrics page, the AutoLyrics setting, and wiring the setting to the inventory scan |

Work continuing meanwhile (no approval needed): whisper.cpp and `small.en` licence
investigation, AutoLyrics safeguards (work scheduling conditions per O6, regeneration guards),
Audio Lab work outside accounting, and maintenance of the existing engines. No phone access.

---

## 7. Owner decisions (2026-12-15): binding

### 7.1 D3: approved with corrections
- Single credit timeline: exactly one song is credited at any moment, and credit flips at C.
  Qualification thresholds and chart accounting are unchanged.
- An automatic Fusion or crossfade handoff is never recorded as a listener skip
  (`end_reason = completed`, `ending_kind = fusionHandoff` / `crossfadeHandoff`).
- **Manual Next before C keeps today's manual-skip meaning for the outgoing song**: its session
  ends `skipped` (`ending_kind = userSkip`), and the incoming song becomes primary at once.
  This replaces the §1.3 row and Q5. Test T4 is revised accordingly.
- Manual Next after C is an ordinary skip of the incoming song (unchanged).
- **A handoff is not a qualified stream.** Qualification comes only from credited time against
  the existing thresholds; reaching C does not qualify a song by itself.
- Nothing (overlap, preview, silence, analysis, preload) may inflate credited time.
- Fusion and crossfade off: behaviour identical to today.
- Short songs and Audio Edits keep the existing qualification rules (R-2, R-8, R-13).
- Ending records are device-local in 1.7, in a new table (additive migration only).
- T1–T33 become executable tests before implementation, plus regression cases for: Next before
  C, qualification at an automatic handoff, and interrupted transitions.

### 7.2 Fusion content-drop limits: revised
Non-silent audio intentionally omitted from the outgoing song by an automatic transition:

| Personality | Ceiling |
|---|---|
| Subtle | Trusted trailing silence only (no musical content) |
| Balanced | min(5 s, 2 % of the recording) |
| Bold | min(10 s, 5 % of the recording) |

- A ceiling, never a target: the planner removes as little as the transition needs.
- Meaningful endings, intentional pauses and continuous-album transitions are preserved.
- A plan that would exceed the ceiling uses a shorter overlap, otherwise gapless.
- §1.4's 10 s / 5 % (Balanced) and 20 s / 10 % (Bold) remain research candidates only.

### 7.3 S-A6: approved as proposed (§2)
Thresholds, margins, maximum trims, ramps and protected categories as in §2.2–§2.6. **Off by
default.** Files are never modified; nothing is trimmed on incomplete or unreliable analysis.
Real-device listening QA is required before the feature is production-ready.

### 7.4 AL5: approved
The wording in §3.2–§3.3, with these revisions:
- `skippedInstrumental`: **No sung words recognised** (replaces "No singing detected").
- Time limit reached (`failed`, `timeLimit`): **Generating took too long. You can try again.**
- Over the audio-length limit: **This song is too long to generate lyrics for.**

Draft labels do not relax the accuracy requirement: the ~31 % word error rate and the accepted
67 % example are not acceptable final-quality evidence (O4 stands). Manual correction stays
optional, never a prerequisite.

### 7.5 Model hosting: approved
Hugging Face, with the model file pinned to an immutable revision. Requirements: explicit
consent before downloading; size and SHA-256 verified; licence notices kept; no bundled model;
no paid hosting or recurring cost; no audio upload; transcription works offline once downloaded;
the model can be removed and downloaded again; hosting stays configurable; network failures and
unavailable downloads are handled gracefully.

### 7.6 Scope
These decisions authorise F4-2, F4-3, F5 (Fusion planning and engine transitions), AL5 and the
model download. `just_audio` stays the default engine until the native engine is verified on a
device. No phone use, no merge into `main`, no PR, no production deployment. Musical quality and
device behaviour are reported as unverified until tested.

## 8. Owner decisions, round 2 (2026-12-15): binding

1. **Fusion and silence:** Fusion may skip confirmed silence during its own transitions even
   when the standalone "Skip silence" setting is off. All S-A6 reliability and album-continuity
   protections still apply (implemented as `pkg7-fusion-planning` §20.6 item 1).
2. **Generate now:** an immediate, explicitly requested attempt for one song. It may override
   the charging and idle conditions, but keeps the per-song time limit, thermal safeguards,
   cancellation, privacy (on-device only) and playback priority. If it cannot run during
   playback, the listener is told why.
3. **Existing library:** processing songs that were already in the library needs a separate
   opt-in. Turning AutoLyrics on does not start transcribing the library. The resumable
   inventory scan and bounded processing stay.
4. **Wording:** the Crossfade, Fusion and AutoLyrics settings and consent wording is not approved
   until the owner reviews the exact text.
5. **Device QA:** a consolidated session is prepared first (plan, interactions, build identity,
   rollback, owner participation). Production Sonus is never touched, and the session starts only
   when the owner confirms the phone is available. Native playback and transition quality come
   before AutoLyrics.

## 9. Owner decisions, round 3 (2026-12-15): wording approved with corrections

Binding. The wording presented for review is approved, with these corrections (as built):

- **Fusion**: "Sonus automatically chooses how each song flows into the next. It may skip
  confirmed silence between songs. When Fusion is on, it replaces crossfade."
- **Subtle**: "Gentle transitions that preserve all audible music." Balanced and Bold unchanged.
  The content-drop limits (§7) are unchanged.
- Crossfade labels, durations and the Data & privacy line: approved as presented.
- AutoLyrics settings, model states, consent (including the Hugging Face network-address
  disclosure), explanations, errors and Lyrics-page status lines: approved as presented,
  including the round-2 waiting, refusal and failure lines and the existing-library switch.
- **Confirmations name their action.** No generic "Replace":
  - Regenerate lyrics: "Regenerate these lyrics? Sonus removes the generated lyrics and makes
    new ones. This can't be undone." Buttons: Cancel / Regenerate lyrics.
  - Regenerate timing: "Regenerate the timing? Sonus removes the generated timing and times the
    words again. The words aren't changed. This can't be undone." Buttons: Cancel / Regenerate
    timing.
  - Remove lyrics: "Remove these generated lyrics?" Buttons: Cancel / Remove lyrics.
  - Remove timing: "Remove the generated timing? The words are kept." Buttons: Cancel / Remove
    timing.
  - Remove the lyrics model dialog: Cancel / Remove model.
  The new confirmation sentences above are narrow corrections made under this decision; they are
  listed for the owner's information.
- **User-edited lyrics are never overwritten.** Regenerate is refused by the store when the text is
  no longer Sonus's. Remove re-reads the stored lyrics after the dialog and clears only texts whose
  source is still `generated`; if none is, nothing changes and the page says "These lyrics aren't
  Sonus's anymore, so they weren't changed." (tests: lyrics_page_auto_lyrics_test "never clears
  lyrics the listener edited while the dialog was open", "keeps plain lyrics that are not Sonus's").
- Generate now and the existing-library opt-in: approved as implemented (§8). The queued state is
  visible ("Waiting to generate lyrics" + reason) and cancellable (Cancel).
- Device QA: the plan is accepted as preparation only. Phone use needs separate explicit
  authorisation.

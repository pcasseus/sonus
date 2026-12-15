# Sonus 1.7 — AutoLyrics thresholds (O3 documentation)

**Status: documentation for owner decision O3, which is NOT approved.** The thresholds below are a
starting point. They were calibrated on 20 songs of Windows host data. They are **not validated** to
reliably identify incorrect lyrics or incorrect timing, and nothing in Sonus may claim they do.

**Date:** 2026-12-14. **Code:** `lib/core/lyrics/auto_lyrics/alignment/lyrics_alignment_thresholds.dart`
(`LyricsAlignmentThresholds.v1`, aligner `algorithmVersion` 1).

**Quality tiers (owner, 2026-12-14).** What these thresholds gate is at best **tier 2, technically
functional synchronisation**: timing for existing trusted text (AL2). Tier 1 is experimental
transcription (AL3, not built). **Tier 3, production-quality automatic lyrics, is not met.** The
schema cannot store tier 3 (`auto_lyrics_status.quality_tier IN (1, 2)`). The 30 % word error figure in
AL0 is an interim experiment criterion for AL3 only, never a release bar, and is not used here.

**How to read the numbers.** Every measurement here is **Windows host data** (the AL0 whisper.cpp runs
on an Intel i9-13980HX). None is a phone benchmark. The phone has not been touched.

## 1. Data and method

- **Songs.** The 20 English songs of JamendoLyrics MultiLang used in AL0 (AL0 report §2). Mostly
  independent pop and rock. No owner music. No instrumental-only track (AL0 §4).
- **Recognised words.** The existing AL0 whisper.cpp outputs (release `b5907`, DTW token timestamps), for
  `small.en` q5_1 (the O1 baseline), `base.en` q5_1 and `tiny.en` q5_1. Nothing was re-run.
- **Trusted text.** The dataset's own line texts. They match what is sung, so they are a **best case**:
  real embedded USLT or `.txt` sidecars often differ from what is sung (missing repeats, "Chorus x2",
  different words). That case is covered only by the synthetic unit tests.
- **Truth.** The dataset's line start times. A line's error is the absolute difference between its
  timed start and the reference start.
- **Tooling.** Outside the repository, in `C:\Projects\Sonus\research\autolyrics-al0\`:
  - `scripts/al2_export.py` converts AL0 results to aligner input;
  - `scripts/al2_eval.dart` runs the app's own `LyricsAligner` (imported from the worktree) and scores
    it;
  - results are in `results/al2_eval/<model>/al2_eval_all.json` and `al2_eval_console.txt`.
  - No lyrics or audio from the dataset were copied into the app repository.

**Definitions used for false acceptance and false rejection**
- **Line false acceptance:** a timed line more than 1 s from the reference (also reported: > 2 s).
- **Line false rejection:** a withheld line that had a candidate time (some anchored words) within 1 s of
  the reference. Lines with no anchored word at all have no candidate and are counted separately.
- **Song false acceptance:** an accepted song where fewer than 80 % of its timed lines are within 1 s.
- **Song false rejection:** a withheld song whose candidate lines would have covered at least half of
  its lines with at least 80 % of them within 1 s.

These definitions are mine, for this calibration. They measure timing only; the text is trusted.

## 2. The thresholds

### 2.1 Alignment (AL2), implemented

| Threshold | Value | Origin | Effect |
|---|---|---|---|
| `minRecognisedWords` | 20 | AL0 O3 proposal ("likely instrumental") | Song withheld if fewer words remain after sound tags and loops are removed |
| `minAnchoredWordShare` | 0.5 | AL0 O3 proposal | Song withheld if under half of the text's required sung words are anchored |
| `minTimedLineShare` | 0.5 | **New (AL2)** | Song withheld if under half of its sung lines can be timed |
| `minAnchorRun` | 2 | **New** (AL0 measured run 1) | A matched word anchors timing only within 2+ consecutive matches |
| `minLineCoverage` | 0.5 | **New** | Line withheld if under half its required words are anchored |
| `maxLineSpan` | 12 s | **New** | Line withheld if its anchors spread wider (matched across a gap) |
| `minLoopRepeats` / `maxLoopPhraseWords` | 6 / 8 words | AL0 O3 proposal (6 identical segments), adapted to words | A phrase repeated 6+ times in a row is dropped unless the text repeats it as often |
| `minSecondsPerWord` / `maxSecondsPerWord` | 0.15 / 0.6 s (default 0.3) | **New** | Clamp on the song's word rate, used to place a line whose first words were not heard |

Rules without a number:
- **Repeated lines.** Between timed lines whose text is unique, a repeated line is timed only if every
  repetition there was matched and the recogniser heard no more repetitions than the text has.
  Otherwise every repetition in that stretch is withheld.
- **Repeat markers and labels.** A line marked "(x2)" or "[repeat]" is never timed. Section labels
  ("[Chorus]", "Verse 2:") are never written.
- **Time order.** Anchors keep the longest run whose times never go back. A line may not start at or
  before the previous timed line.
- **Backing vocals.** Words in parentheses may go unheard without counting against a line or the song.
- **Confidence.** Per line: anchored share × mean engine probability of its anchored words. Per song:
  anchored word share × mean engine probability of the anchored words. **The confidence is not used
  as a gate** and is stored for display and later calibration only (see §4).

### 2.2 Transcription (AL3), implemented as provisional v1

These are the AL0 proposals for draft transcription. Since 2026-12-15 they are in code as
`TranscriptionThresholds.v1` (`lib/core/lyrics/auto_lyrics/transcription/transcription_gate.dart`),
with one engineering addition (at least 10 recognised words), and are still **not approved** (O3).
Their behaviour on AL0's host transcripts is in `SONUS_1_7_AUTOLYRICS_AL3_ENGINE.md` section 6. Their AL0 host
behaviour (AL0 report §3.6, `small.en`, 20 songs) is:

| Proposal | AL0 host behaviour |
|---|---|
| Song mean word probability ≥ 0.85 | Kept 16 of 20 songs. Rejected no song with WER ≤ 35 % except one borderline song at 36 %. Let through one song with 67 % WER at mean p 0.91 (confidently wrong). So 1 of the 3 songs with WER > 50 % was accepted |
| Stricter: mean p ≥ 0.88 | Kept 13 of 20; one bad song still accepted |
| Line mean p < 0.5 withheld | Segment probability separates good from bad weakly (AUROC 0.72). A p 0.8 cut raised precision only from 82 % to 85 % while discarding 16 % of correct words |
| Loop: ≥ 6 identical consecutive segments | Catches the observed loops (34× and 44× phantom lines); not separately scored |
| Voice-activity gating | Not measured (AL0 §4) |

## 3. Measured behaviour (Windows host data, 20 songs, 868 sung lines)

### 3.1 v1 thresholds by model

| Model | Songs accepted | Timed lines (of 868) | Line median / p95 error | Timed within 0.5 s / 1 s | Line false acceptance > 1 s / > 2 s | Song false acceptance | Song false rejection |
|---|---|---|---|---|---|---|---|
| **small.en** | **18 / 20** | **612 (70.5 %)** | **0.19 / 0.63 s** | **92.2 % / 97.5 %** | **15 lines (2.5 %) / 6 (1.0 %)** | **0 of 18** | **0 of 2** |
| base.en | 14 / 20 | 489 (56.3 %) | 0.13 / 1.48 s | 89.4 % / 92.4 % | 37 (7.6 %) / 17 (3.5 %) | 2 of 14 | 3 of 6 |
| tiny.en | 9 / 20 | 301 (34.7 %) | 0.32 / 1.35 s | 81.4 % / 93.7 % | 19 (6.3 %) / 9 (3.0 %) | 1 of 9 | 3 of 11 |

**For comparison, AL0's own alignment** (edit-distance anchors with interpolation, every line timed;
`results/summary_alignment.csv` and AL0 report §3.3), on `small.en`:
- all 20 songs: line median 0.22 s, p95 27.6 s, 85 % within 1 s, 12.3 % more than 2 s off;
- with AL0's 50 % anchor gate (19 songs): p95 5.0 s, 90 % within 1 s, 7.9 % more than 2 s off.

v1 cuts gross errors (> 2 s) from 7.9 % to 1.0 % of shown lines. The cost is coverage: 29.5 % of
lines are not shown (withheld, or in a withheld song).

**The two songs withheld on `small.en`:**
- Avercage "Embers": the recogniser output only `[MUSIC]`. Withheld by all three song gates. Correct.
- LUNABLIND "Vision": the final choruses were matched to the wrong repetitions, about 15 s off. The
  repeat rule withheld them, which left 49 % of lines timed (below 50 %). Its candidate lines were not
  80 % within 1 s, so this counts as a correct rejection.

### 3.2 Line false rejection (`small.en`, v1)

| Withheld because | Withheld lines with a candidate time | Candidate within 1 s (would have been right) |
|---|---|---|
| unmatched (coverage < 0.5) | 55 | 48 |
| ambiguous repeat | 40 | 27 |
| song withheld (LUNABLIND's timed lines) | 26 | 26 |
| implausible timing | 2 | 0 |
| **Total** | **123** | **101 (82 %)** |

A further 133 withheld lines had no anchored word at all (no candidate time).

So most withheld lines that had a candidate would have been right. The rules are **conservative by
design** (owner rule: uncertain lines withheld, never shown as confident): they trade coverage for
fewer wrong lines. The repeat rule is the main source of errors it prevents (13 of its 40 candidates
were wrong) and the main source of correct lines it hides (27).

### 3.3 Sensitivity (`small.en`)

| Variant | Songs | Timed lines | ≤ 1 s | > 2 s | Song FA / FR |
|---|---|---|---|---|---|
| v1 | 18 | 70.5 % | 97.5 % | 1.0 % | 0 / 0 |
| `minAnchorRun` 1 | 19 | 76.5 % | 97.6 % | 1.2 % | 0 / 0 |
| `minLineCoverage` 0.34 | 19 | 75.5 % | 97.6 % | 1.1 % | 0 / 0 |
| `minAnchoredWordShare` 0.6 | 15 | 64.1 % | 97.7 % | 1.1 % | 0 / 2 |
| no song gates | 20 | 73.5 % | 97.6 % | 0.9 % | 1 / 0 |

On `small.en`, a looser anchor run or line coverage would show about 5 more percentage points of lines
at the same error. On `base.en` the looser anchor run made the tail worse (p95 1.48 → 1.74 s, > 2 s
3.5 → 4.1 %). v1 keeps the stricter values until the owner's own library can be measured.

## 4. What these numbers do not show

- **Not validated.** 20 songs from one dataset is far too few to set a reliable gate. The confidence
  numbers of the 18 accepted `small.en` songs range from 0.43 to 0.90 with **no bad song among them**,
  so nothing here shows whether the confidence separates good from bad timing. It is not used as a gate.
- **Best-case text.** The trusted text here matched the singing exactly. Embedded or sidecar lyrics that
  omit repeats or differ from the recording will be withheld more often (by design). How often is
  unmeasured.
- **No instrumental track.** The instrumental-with-phantom-words behaviour is shown only by synthetic
  tests (loops dropped, song withheld, nothing stored).
- **Not phone numbers.** The same model and decoder should give near-identical words on the phone
  (AL0 §9 step 7), but that is unverified.
- **Text accuracy is not measured here at all.** AL2 keeps the trusted text as it is; only timing is
  generated.

## 5. Before O3 can be approved

1. Measure the owner's own library: songs that already carry trusted timed lyrics (SYLT or `.lrc`)
   give a reference without anyone typing or timing anything (plan §17.4). This needs a separately
   authorised session. Nothing leaves the device or the computer.
2. Include songs whose embedded text differs from the recording, rap, and instrumentals.
3. Report the same false acceptance and false rejection tables per threshold, and decide each value.
4. Recalibrate the AL3 transcription gates (§2.2) once the native engine produces output on the phone.

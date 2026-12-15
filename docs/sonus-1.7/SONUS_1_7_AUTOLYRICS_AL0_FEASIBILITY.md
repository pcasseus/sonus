# Sonus 1.7 — AutoLyrics AL0: Feasibility and Performance Report

**Ticket:** AL0 (plan §17.4; acceptance criterion §11 item 6a; gap audit Part 1 §1.2a, §1.3).
**Date:** 2026-12-14. **Base:** `40588a6`. **Status:** research report. No app code was changed and no
dependency was added. Nothing touched the phone. No audio was uploaded anywhere.

**How to read the numbers in this report**
- **Measured (host)** numbers were measured on this Windows computer (Intel Core i9-13980HX, 24 cores /
  32 threads, x86-64 with AVX2, CPU only). They are **not** phone numbers.
- **Published** numbers come from the cited sources.
- **ESTIMATE** marks my own reasoning or arithmetic. Every phone speed in this report is an estimate
  until the device session in §9 is run.
- **UNVERIFIED** marks a claim I could not confirm from a primary source.

## 1. Executive summary

**The honest answer.** Fully automatic synchronised lyrics, with no manual preparation, are
**achievable on-device today**. With the best model that is practical on a phone, they are **draft
quality, not accurate**.
- The best practical model was whisper.cpp with Whisper `small.en`, quantised to 190 MB.
- On 20 independent English songs it got about **7 in 10 sung words right** (WER 31.5 %), measured on
  the host.
- Results varied by song: 11 of 20 songs had ≤ 30 % word error and 3 had more than 50 %; one of those
  produced nothing.
- **Line timing is good** wherever the words are recognised: median line-start error 0.20 s, and 96 % of
  recognised lines within 1 s.
- Every open model tested sometimes **invents text** confidently. Examples are a repeated phantom line
  over a whole song, and lines in an instrumental break with token probability 0.98. So the
  "never confident-looking fabrications" rule needs explicit safeguards, not just a probability cut-off.
- The only system with clearly better sung-lyrics accuracy found is a commercial cloud service
  (AudioShake, 16–17 % WER on the public benchmark). It costs roughly 200× more than general cloud ASR
  and needs uploading the audio.

**Recommendation.**
1. Build AutoLyrics on **whisper.cpp (MIT) with `small.en` q5_1**, downloaded on demand. Run it natively
   (JNI) from a 16 kHz decode of the existing native pipeline.
2. Make it **automatic for newly imported songs**, under a narrow D6 amendment: charging and idle, one
   song at a time, cancellable.
3. Gate the output conservatively:
   - a song-level confidence gate;
   - a repetition-loop detector;
   - voice-activity gating, so non-vocal sections get no text;
   - "Generated" labelling.
4. Store results as `generated`, **local-only** by default.
5. Do **not** use on-device vocal separation. It costs about 1× real time on a 24-core laptop and
   2.1 GB RAM. As recogniser input it made transcription **worse** in the songs tested here and in
   published results.
6. Ship line-level timing; defer word-level.
7. Treat AL1b (licensed lyrics) and AL7 (cloud) as owner-gated options, not the backbone.

This does **not** silently downgrade the goal. Automation is fully met: no finding, typing, importing
or timing is needed. Accuracy is the open gap. The owner decides whether "draft quality, clearly
labelled and gated" meets §11 item 6a, or whether 6a's accuracy bar requires the paid cloud option
(§7, decision O7).

**Go / no-go per ticket**

| Ticket | Verdict | Basis |
|---|---|---|
| AL1 missing-lyrics detection + per-song status | **GO** | No audio needed. Precedence and `generated` source already exist (§8.3) |
| AL1b authorised retrieval | **GO only after D5** (research done) | Authorised providers need a commercial contract; the free synced source (LRCLIB) is not authorised (§6) |
| AL2 align existing plain text | **GO** | Same Whisper run, used only for timing anchors: median line error 0.21 s, 90 % of lines within 1 s on the 19/20 songs the gate keeps (§3.3) |
| AL3 transcription for songs with no text | **CONDITIONAL GO** (owner accepts draft quality) | WER 31.5 % host-measured (median song 29 %), with gating (§3.1, §3.6) |
| AL4 automatic processing of new imports | **GO after D6 amendment** | Proposal D6-A (§8.2) |
| AL5 review UI (Generated label, confidence, correct, regenerate) | **GO**, required with AL3 | Draft-quality output must be visibly marked |
| AL6 word-level timing | **NO-GO for 1.7** | Word starts: median 0.24 s, but only 63 % within 0.3 s and p95 1.07 s; deletions leave gaps (§3.2) |
| AL7 consented cloud processing | **NO-GO by default**; documented option | General cloud ASR is the same Whisper-class accuracy. Only a lyrics-specialised paid service is materially better (§7) |

## 2. Method (host measurement)

- **Evaluation set.** The 20 English songs of **JamendoLyrics MultiLang**
  ([Hugging Face](https://huggingface.co/datasets/jamendolyrics/jamendolyrics); Creative Commons songs;
  annotations MIT).
  - It provides word-level start/end timings and line timings
    ([Durand et al. 2023](https://arxiv.org/abs/2306.07744)).
  - Transcription references are the **Jam-ALT** revised lyrics
    ([Hugging Face](https://huggingface.co/datasets/jamendolyrics/jam-alt),
    [Cífka et al. 2024](https://arxiv.org/abs/2408.06370)).
  - The set holds 72 minutes of audio and 18.8 minutes of non-vocal sections (gaps ≥ 5 s with no sung
    word): intros, solos, outros.
  - No owner music was used. Nothing was uploaded.
- **Runtime.** whisper.cpp release `b5907` (the same C/C++ library the Android route would use), official
  Windows x64 CPU build.
  - Models were the official quantised GGML files: `tiny.en-q5_1`, `base.en-q5_1`, `small.en-q5_1` and
    `large-v3-turbo-q5_0`.
  - Settings: language `en`, 8 threads, beam 5 (turbo: greedy), DTW token timestamps (`-dtw`, which
    needs flash attention off).
- **Audio.** MP3 decoded and resampled to 16 kHz mono 16-bit, standing in for the proposed native decode.
- **Scoring.** My own scripts, simpler than the official `alt-eval` normalisation, so absolute WERs are
  not digit-for-digit comparable with published ones:
  - lower-cased, punctuation removed, Jam-ALT backing vocals in parentheses kept;
  - recogniser sound tags like "(upbeat music)" and "[MUSIC]" dropped before scoring;
  - corpus WER;
  - timing: absolute start error of correctly recognised words and of each line's first word;
  - non-vocal output: words emitted inside the annotated gaps;
  - calibration: AUROC of segment confidence vs whether at least half the segment's words are right.
- **Separation.** HTDemucs (`htdemucs`, demucs 4.1.0, CPU, 16 threads). This ran on an 8-song subset
  because of its cost.
- **Peak memory** is the process's peak RSS/working set on Windows.

**Where everything is (not committed; research folder only).**

`C:\Projects\Sonus\research\autolyrics-al0\` holds:
- `scripts/`: all scripts (`prep_audio.py`, `run_whispercpp.py`, `evaluate.py`, `align_eval.py`,
  `separate.py`, `vocal_gate.py`, `song_conf.py`, `loops.py`, `summarise.py`, and the unrun `ctc_align.py`
  and `run_fasterwhisper.py`);
- `results/<run>/`: raw whisper.cpp JSON (tokens, probabilities, DTW times) and logs per song, plus
  `_run.json` (timing, memory) and `_eval.json` / `_align_eval_*.json` (scores);
- `results/summary_transcription.csv` and `results/summary_alignment.csv`;
- `data/`: the evaluation audio and the separated stems;
- `models/`, `tools/`, `venv/`.

About 1.3 GB was downloaded in total.

**Process note.** The HTDemucs model was first downloaded by demucs into the user cache
(`~/.cache/huggingface`, created by this run). It was **moved** into `research/autolyrics-al0/models/hf`
and later runs pinned `HF_HOME`/`TORCH_HOME` there.

## 3. Measured results (host, i9-13980HX; not phone numbers)

### 3.1 Transcription accuracy and cost (20 songs unless stated)

| Model (whisper.cpp) | File | WER | Sub / Del / Ins | Median song WER | Real-time factor (8 threads) | Peak RAM |
|---|---|---|---|---|---|---|
| tiny.en q5_1 | 32 MB | 61.8 % | 31.9 / 20.7 / 9.2 % | 58.1 % | 0.039 | 363 MB |
| base.en q5_1 | 60 MB | 47.4 % | 27.4 / 9.6 / 10.4 % | 41.8 % | 0.076 | 450 MB |
| **small.en q5_1** | **190 MB** | **31.5 %** | 11.4 / 14.7 / 5.4 % | **29.0 %** | **0.18** | **831 MB** |
| large-v3-turbo q5_0, greedy (6-song subset) | 574 MB | 49.0 % (small.en on the same 6: **37.1 %**) | 16.4 / 11.5 / 21.1 % | 36.7 % | 0.61 | 1,046 MB |

- **Real-time factor** is wall time divided by audio duration. 0.18 means a 4-minute song takes about
  43 s on 8 host threads.
- **Turbo.**
  - The full 20-song turbo run with beam 5 was stopped after one song (RTF about 1.1). That song
    produced the same phantom line 34 times ("I'm a fan of the world"), so it is kept as evidence
    (`results/wcpp_turbo-q5_0_dtw_beam5_aborted_after_1song`).
  - The greedy subset run hit a 44-segment loop on another song (WER 221 %).
  - Without that song, turbo beat small.en on 3 of the remaining 5.
  - Turbo is not justified on a phone: 3.3× slower, 1 GB RAM, more loops and more invented text in
    non-vocal gaps (66 words/min).
- **Per-song spread (small.en).**
  - Song WERs: 0.08, 0.11, 0.12, 0.14, 0.17, 0.21, 0.23, 0.27, 0.27, 0.28, 0.30, 0.33, 0.36, 0.36,
    0.36, 0.50, 0.50, 0.56, 0.67, 1.00.
  - The 1.00 song (Avercage, "Embers") was transcribed as `[MUSIC]` throughout: a **safe** total failure,
    with no text.
  - tiny.en did the same on another song.
- **Comparison with published numbers.**
  - Whisper large-v2/v3 score 36–44 % WER on Jam-ALT English under the official normalisation
    ([Table 1](https://arxiv.org/html/2408.06370)).
  - My simpler normalisation is more lenient, so 31.5 % for small.en should be read as "Whisper-class",
    not as better than large.

### 3.2 Timing of recognised text (transcription mode, DTW token timestamps)

| Model | Line start error: median / p95 | Lines within 0.5 s / 1 s | Line first words recognised | Word start: median / p95 | Words within 0.3 s |
|---|---|---|---|---|---|
| tiny.en | 0.33 / 4.43 s | 76 % / 89 % | 51 % | 0.41 / 3.95 s | 25 % |
| base.en | 0.12 / 1.90 s | 91 % / 92 % | 63 % | 0.15 / 3.13 s | 79 % |
| **small.en** | **0.20 / 0.65 s** | **92 % / 96 %** | **74 %** | 0.24 / 1.07 s | 63 % |
| turbo (6 songs) | 0.20 / 1.82 s | 89 % / 91 % | 71 % | 0.22 / 1.61 s | 67 % |

- **Line level (required).**
  - When small.en recognises a line's first word, its start is within 1 s 96 % of the time.
  - That is good enough for a karaoke-style line highlight, given that a listener-adjustable offset
    (L2) already exists.
- **Word level (advanced).**
  - About a third of correctly recognised words are more than 0.3 s off. A quarter of the reference words
    are missing altogether (deletions plus substitutions), so word highlighting would visibly stutter.
  - → AL6 NO-GO for 1.7.

### 3.3 Aligning known text (AL2) with the same model

- **Method.** The known lyrics (here the JamendoLyrics words, standing in for embedded USLT or `.txt`)
  were aligned to the recognised words by edit distance.
  - Matched words take the recognised time; the others are interpolated.
  - No extra model is needed.
- **Gate.** A song whose known text is less than 50 % anchored is withheld.

| Model | Songs kept by gate | Line median | Line p95 | Lines ≤ 0.5 s | Lines ≤ 1 s | Lines > 2 s off |
|---|---|---|---|---|---|---|
| tiny.en | 12 / 20 | 0.34 s | 11.1 s | 67 % | 78 % | 14.9 % |
| base.en | 16 / 20 | 0.15 s | 4.2 s | 79 % | 84 % | 8.7 % |
| **small.en** | **19 / 20** | **0.21 s** | 5.0 s | **84 %** | **90 %** | 7.9 % |

- **Where the gross errors come from.**
  - Long stretches the recogniser skipped, where interpolation spans tens of seconds.
  - **Repeated choruses**: the text matcher can attach a chorus to the wrong repetition when one
    repetition was not recognised.
- **Without the gate,** the one song small.en heard as `[MUSIC]` gets meaningless timing (100 s off).
  The gate is essential.
- **Improvement path (not measured; §4).**
  - A CTC forced aligner over the audio handles repetitions acoustically and gives every word a time.
  - It needs a commercially licensed acoustic model (`MMS_FA` is non-commercial). Candidates: the
    English wav2vec2-base-960h via sherpa-onnx.
  - The script is ready (`scripts/ctc_align.py`) but was not run (§4).
- Published singing-specific aligners reach 0.15–0.22 s average word error on this dataset (§5.2).

### 3.4 Vocal separation (8-song subset)

- **Cost.**
  - HTDemucs on CPU with **16 threads**: RTF **0.99**, so a 4-minute song took about 4 minutes.
  - Peak RAM **2.08 GB**.
  - ESTIMATE for the phone: several times slower than real time, plus memory pressure. Not viable as a
    routine on-device step.
- **Separated vocals as the recogniser input.** Only 3 of 8 songs completed before the run was
  stopped; see §4.
  - Two songs got slightly *worse* (HILA 8 → 16 % WER, Cortez 11 → 13 %).
  - On the third, the vocal stem produced a **hallucination loop**: 88 segments, 4 distinct texts,
    "I'm going to go ahead and do a couple of slides", WER 569 %.
  - This matches Jam-ALT: "inputting isolated vocals (+demucs) tends to substantially degrade the
    results" ([Cífka et al.](https://arxiv.org/html/2408.06370)).
- **Separated vocals as a voice-activity gate** (after [Syed et al. 2025](https://arxiv.org/html/2506.15514v1)).
  - Method: words from the normal mix transcription are kept only where the vocal stem has energy.
  - WER 38.2 → **36.6 %** on the 8 songs.
  - Words emitted inside non-vocal gaps fell from 51 to 11 (1.6 per minute of gap).
  - This is a real but modest gain, at the full separation cost.
- **Conclusion: no on-device separation.** Use a cheap voice-activity detector instead. whisper.cpp
  bundles Silero VAD (0.9 MB model, `--vad`). It was not measured here (§4).

### 3.5 Instrumentals and invented text

- **Non-vocal sections (18.8 min across 20 songs).** small.en emitted 8.9 words/min there, in 9 of 20
  songs. base.en: 16.8; tiny.en: 9.9; turbo: 66.
- **What was emitted.** Inspecting it shows a mix of:
  - unannotated real vocals ("whoa", "doo da doo"; harmless);
  - **pure inventions**, for example base.en repeating "Homey you ain't down with the team" 14 times
    over an instrumental outro, at probability 0.98.
- **Implications.**
  - Token probability does **not** catch these.
  - A **repetition-loop detector** (≥ 6–8 identical consecutive segments) plus **VAD gating** must be
    part of AL3.
  - **Instrumental songs:** the whole-song `[MUSIC]` outputs show that the model often declines to
    transcribe instrumentals, but a fully instrumental track was not tested in isolation (§4).

### 3.6 Confidence calibration

- **Segment level.**
  - Mean token probability separates good from bad segments only weakly: AUROC 0.72 for small.en, 0.55
    for base.en.
  - Withholding segments below p 0.8 raises small.en's precision only from 82 % to 85 %, while discarding
    16 % of correct words.
  - → Segment probability is not a reliable "uncertain line" marker on its own.
- **Song level (useful).**
  - For small.en, a song's mean word probability correlates with its WER (Spearman ρ = −0.79).
  - A gate of **mean p ≥ 0.85** keeps 16 of 20 songs and rejects no song with WER ≤ 35 % (it rejects one
    borderline song at 36 %). It lets through one song with WER > 50 %: Ridgway, 67 % at mean p 0.91,
    which is confidently wrong.
  - The same gate on base.en is much weaker (ρ = −0.38).
- **Proposed v1 gating** (a starting point; recalibrate on the owner's library, §10):
  - withhold the song if mean p < 0.85, or if fewer than 20 words are recognised (likely instrumental:
    "No lyrics detected");
  - drop any run of ≥ 6 identical consecutive segments (loop);
  - drop words outside VAD speech;
  - withhold lines whose mean p < 0.5.

### 3.7 Phone extrapolation (ESTIMATE)

- **The phone.**
  - The owner's SM-S948U is a US Galaxy S26 Ultra with the **Snapdragon 8 Elite Gen 5 for Galaxy**
    (2 × 4.6–4.74 GHz + 6 × 3.62 GHz Oryon V3; 12–16 GB RAM)
    ([Google Fi spec](https://fi.google.com/about/phones/samsung-galaxy-s26-ultra-specs),
    [GSMArena](https://www.gsmarena.com/samsung_galaxy_s26_ultra_5g-14320.php)).
  - Geekbench 6: about 3,700 single-core / 11,200 multi-core
    ([Notebookcheck](https://www.notebookcheck.net/Samsung-Galaxy-S26-Ultra-thrashes-iPhone-17-Pro-Max-harder-than-ever-in-latest-Geekbench-6-run.1231556.0.html)).
  - The host i9-13980HX scores about 2,800–3,000 / 18,000–20,000
    ([Geekbench browser](https://browser.geekbench.com/processors/intel-core-i9-13980hx)).
- **Reference point.**
  - A published user report puts large-v3-turbo q8 on an older Snapdragon 8 Gen 3 phone CPU at about
    0.5 s per second of audio ([pickscribe #112](https://github.com/pickforge/pickscribe/issues/112)).
  - My host turbo q5_0 greedy run was 0.61 on 8 threads. So a recent Snapdragon CPU running whisper.cpp
    is in the same range as this host at 8 threads.
- **Estimate.**
  - small.en q5_1 at about **RTF 0.15–0.4** on 6 phone cores while cool: a 4-minute song in about
    **40 s – 1.6 min**, peak RAM about 0.85 GB.
  - Worse when thermally throttled (§8.6).
- **Battery (ESTIMATE).** At an assumed 5–8 W package power for one minute per song, that is about
  0.1 Wh, or roughly 0.5 % of a ~19 Wh (5,000 mAh) battery per song. 100 newly imported songs would cost
  about half a charge, which is why charging-only scheduling is proposed.

## 4. Not measured, and why

**Stopped by memory pressure.** The final measurement batch was stopped by Claude Code's low-memory
safeguard, not by a fault in the command. Per that safeguard it was **not restarted**. It was:
small.en on separated vocals for 8 songs (3 completed, kept as
`results/wcpp_small.en-q5_1_dtw_VOCALS_partial3_killed_low_memory`), on accompaniment-only stems, and
with Silero VAD. The following were therefore **not measured** on the host:
- the instrumental false-positive test on accompaniment-only stems;
- Silero VAD gating (whisper.cpp `--vad`);
- CTC forced alignment of known text (`scripts/ctc_align.py`, wav2vec2-base-960h);
- the 4-thread phone-proxy speed run;
- faster-whisper `avg_logprob`/`no_speech_prob` calibration.

To resume, for example in a quieter session:

```
cd C:\Projects\Sonus\research\autolyrics-al0
venv\Scripts\python -I scripts\run_whispercpp.py tools\whispercpp\Release\whisper-cli.exe models\ggml-small.en-q5_1.bin data\separated_htdemucs\no_vocals results\<new-dir> --threads 8 --dtw small.en [--vad models\ggml-silero-v5.1.2.bin]
venv\Scripts\python -I scripts\ctc_align.py data\wav16k results\<new-dir>   (set TORCH_HOME and HF_HOME to models\ first)
```

**Out of scope here:**
- medium/large-v3 locally (RAM limit; published numbers cited instead);
- non-English songs. The owner's library language mix is unknown, and multilingual `small` would be
  needed;
- rap-heavy material beyond the 1–2 songs in the set;
- the owner's own library. Its references would come from songs that already carry trusted lyrics; that
  needs the owner's music on this computer, which it is not.

## 5. Candidate comparison (desk research)

### 5.1 Transcription models and runtimes

| Candidate | Licence (runtime / weights) | Size on disk | Accuracy on sung lyrics | Speed evidence | Android route |
|---|---|---|---|---|---|
| **whisper.cpp + Whisper tiny/base/small (.en, q5_1)** | Runtime MIT ([LICENSE](https://github.com/ggml-org/whisper.cpp/blob/master/LICENSE)); weights MIT ([openai/whisper](https://github.com/openai/whisper)) | 32 / 60 / 190 MB ([ggml files](https://huggingface.co/ggerganov/whisper.cpp/tree/main)) | Measured here, §3 | Measured here (host), §3.5; repo recommends tiny/base on Android ([whisper.android](https://github.com/ggml-org/whisper.cpp/tree/master/examples/whisper.android)) | NDK/JNI (official Android example); Flutter `whisper_ggml` 2.14.1, MIT, bundles whisper.cpp 1.9.5 ([pub.dev](https://pub.dev/packages/whisper_ggml)) |
| **whisper.cpp + large-v3-turbo (q5_0)** | MIT / MIT | 574 MB (q5_0), 874 MB (q8_0) | Measured here, §3 | Measured here (host). Secondary: about 0.5 s per second of audio on a Galaxy Z Fold 6 (8 Gen 3) CPU with q8, slower when hot ([pickscribe #112](https://github.com/pickforge/pickscribe/issues/112)) | As above |
| Whisper large-v3-turbo on the Qualcomm NPU (Qualcomm AI Hub) | Card: apache-2.0; the deployable SDK licence is UNVERIFIED | Not listed | Same model as above | Encoder 281–338 ms per 30 s window and decoder about 6.4–7.3 ms per token on "Snapdragon 8 Elite Gen 5 For Galaxy" ([model card](https://huggingface.co/qualcomm/Whisper-Large-V3-Turbo)) | QNN / ONNX Runtime QNN EP; not a drop-in Flutter route |
| distil-whisper distil-large-v3 | MIT | 756M parameters (GGML size UNVERIFIED) | English only; short-form WER 9.7 vs 8.4 for large-v3 on speech ([card](https://huggingface.co/distil-whisper/distil-large-v3)); no lyrics figure | About 6.3× faster than large-v3 (speech, GPU) | whisper.cpp (GGML build exists) |
| faster-whisper / CTranslate2 | MIT ([repo](https://github.com/SYSTRAN/faster-whisper)) | Same weights | Desktop reference only | Desktop only | None (no Android runtime) |
| sherpa-onnx (Whisper, Moonshine, Parakeet, SenseVoice …) | Apache-2.0 ([repo](https://github.com/k2-fsa/sherpa-onnx)); weights per model | Per model (int8 Whisper sizes UNVERIFIED) | No lyrics figures | No phone figures found | Android arm64; Flutter `sherpa_onnx` 2.0.4, Apache-2.0 ([pub.dev](https://pub.dev/packages/sherpa_onnx)) |
| NVIDIA Parakeet TDT 0.6B v2 | CC-BY-4.0, "ready for commercial/non-commercial use" ([card](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2)) | 600M parameters | Card claims robustness on "song lyrics transcription" but publishes no lyrics benchmark | None on phones | sherpa-onnx (ONNX); whisper.cpp now also ships a `parakeet-cli` (seen in release b5907) |
| Moonshine | MIT for current models; legacy non-English models non-commercial ([repo](https://github.com/moonshine-ai/moonshine)) | Small | Speech-only evaluation | — | Android supported |
| TFLite/LiteRT Whisper ports | Model card MIT for whisper-tiny.en.tflite ([card](https://huggingface.co/nyadla-sys/whisper-tiny.en.tflite)); repo code licence UNVERIFIED | — | — | — | LiteRT; no Flutter plugin evaluated |
| `whisper_flutter_new` | **GPL-3.0**, last published about 2 years ago ([pub.dev](https://pub.dev/packages/whisper_flutter_new)) | — | — | — | **Rejected** (licence, maintenance) |
| Android `SpeechRecognizer` | Platform | — | Not built for music | `EXTRA_AUDIO_SOURCE` file input is optional per recogniser; "not intended to be used for continuous recognition" ([RecognizerIntent](https://developer.android.com/reference/android/speech/RecognizerIntent), [SpeechRecognizer](https://developer.android.com/reference/android/speech/SpeechRecognizer)) | **Rejected** for AutoLyrics |

**Published sung-lyrics accuracy (Jam-ALT, the revised JamendoLyrics transcripts; 79 songs, 4 languages;
[Cífka et al., ISMIR 2024](https://arxiv.org/html/2408.06370), Table 1):**

| System | WER all languages | WER English |
|---|---|---|
| Whisper large-v2 (language given) | 27.9 % | 39.7 % |
| Whisper large-v3 (language given) | 32.6 % | 36.4 % |
| Whisper large-v3 + HTDemucs vocals | 48.0 % | 43.0 % |
| LyricWhiz (Whisper + GPT-4, cloud) | — | 24.6 % |
| AudioShake v3 (commercial, cloud) | 16.1 % | 17.3 % |

The paper: "inputting isolated vocals (+demucs) tends to substantially degrade the results (with the single
exception of large-v2 for English)". A 2025 follow-up ([Syed et al.](https://arxiv.org/html/2506.15514v1))
reaches 20.35 % long-form WER with large-v2 by using separated vocals only to **segment** the mix, not as
the recogniser input. Their scoring normalises text differently from mine, so their percentages and §3's
are comparable in trend, not digit for digit.

### 5.2 Alignment (timing known text)

| Method | Licence | Notes |
|---|---|---|
| CTC forced alignment, wav2vec2 base 960h (torchaudio `WAV2VEC2_ASR_BASE_960H`) | fairseq weights, MIT; HF mirror `facebook/wav2vec2-base-960h` apache-2.0 (UNVERIFIED for the torchaudio copy) | English letters only; 95M parameters; measured here (§3.3) |
| torchaudio `MMS_FA` (1,130 languages) | **CC-BY-NC 4.0**, non-commercial ([docs](https://docs.pytorch.org/audio/stable/generated/torchaudio.pipelines.MMS_FA.html)) | Not usable in a distributed app |
| `ctc-forced-aligner` | Code BSD-2; default model CC-BY-NC 4.0 ([repo](https://github.com/MahmoudAshraf97/ctc-forced-aligner)) | Commercial use needs another model |
| whisperX | BSD-2 ([repo](https://github.com/m-bain/whisperX)) | Per-language wav2vec2 models; check each licence |
| stable-ts `align()` | MIT; **archived, development paused** ([repo](https://github.com/jianfch/stable-ts)) | Reference only |
| whisper.cpp DTW token timestamps (`-dtw`) | MIT ([PR #1485](https://github.com/ggml-org/whisper.cpp/pull/1485)) | Token-level; measured here (§3.2) |
| sherpa-onnx forced alignment | Apache-2.0 | Android-ready route for a CTC aligner |

Published word alignment on JamendoLyrics English (average absolute error / share of onsets within 0.3 s)
([Durand et al. 2023](https://arxiv.org/html/2306.07744v1), comparison table): Stoller 2019 0.82 s / 85 %;
Gupta 2020 0.22 s / 94 %; Durand 2023 0.15–0.16 s / 92–93 %. These are research systems trained for
singing, not shipped mobile models.

### 5.3 Vocal separation

| Model | Licence | Notes |
|---|---|---|
| HTDemucs (Demucs v4) | Code MIT; separate weights licence not stated (UNVERIFIED); **repo archived 2025-01-01** ([repo](https://github.com/facebookresearch/demucs)) | About 80 MB; CPU cost measured here (§3.4) |
| Spleeter 2-stem | Code MIT; weights licence not stated ([repo](https://github.com/deezer/spleeter)) | Older, lower quality; ONNX in sherpa-onnx |
| Open-Unmix | Code MIT; `umxl` weights CC BY-NC-SA (non-commercial) ([repo](https://github.com/sigsep/open-unmix-pytorch)) | `umxhq` weights licence not stated |
| UVR / MDX-Net, BS-/Mel-RoFormer | GUI/code MIT; weights licences unclear ([UVR](https://github.com/Anjok07/ultimatevocalremovergui), [ZFTurbo](https://github.com/ZFTurbo/Music-Source-Separation-Training)) | Licence risk for distribution |
| Samsung Audio Eraser | Proprietary, system feature ([Samsung](https://news.samsung.com/global/faster-real-time-enhanced-audio-eraser-with-the-galaxy-s26-series)) | No third-party API or stem export found |

## 6. Authorised lyrics sources (AL1b; D5 research only)

Nothing was signed up for, no key was used and no request was made to a lyrics API.

| Source | Authorised? | Synced lyrics | Terms relevant to Sonus | Sonus tier (proposal) | What leaves the device |
|---|---|---|---|---|---|
| **Musixmatch API** | Yes, licensed from publishers (its own claim; official pages refused automated fetch, so terms are UNVERIFIED by me) | Line sync on a paid tier (`track.subtitle.get`), word "RichSync" on enterprise (secondary: [minim docs](https://minim.readthedocs.io/en/dev/api-ref/minim.api.musixmatch.TracksAPI.html)) | Responses carry `lyrics_copyright` and tracking pixels/scripts that must be shown/run (secondary); free plan reportedly returns 30 % of the text; pricing not public | `noStore` or `displayOnly` unless the contract says otherwise | Artist, title, duration (or ISRC), IP |
| **LyricFind** | Yes (major publisher deals; [Wikipedia](https://en.wikipedia.org/wiki/LyricFind)) | LRC sync reportedly available ([music-story](https://developers.music-story.com/partners/lyricfind)) | Commercial contract; evaluation licence for development; pricing not public | `displayOnly` / `noStore` per contract | As above |
| LRCLIB | **No** publisher licence found; user-contributed | Yes (line LRC) | No published terms, data licence or caching rules; rate limits about 45–180 requests/min; "openly accessible" ([docs](https://lrclib.net/docs.md)) | Not authorised: do not use as an "authorised source" without an owner risk decision | Track and artist names, IP, User-Agent |
| Genius API | Does not return lyrics text ([lyricsgenius docs](https://lyricsgenius.readthedocs.io/en/stable/reference/api.html)) | — | Scraping risks its terms | Unusable | — |
| Spotify / Apple Music | No public lyrics API; Spotify terms forbid storing Spotify Content including lyrics ([terms](https://developer.spotify.com/terms)) | — | — | Unusable | — |
| NetEase, QQ, Textyl and similar | Unofficial, not authorised (UNVERIFIED in depth) | — | — | Unusable | — |

**Conclusion for D5.** An authorised provider exists (Musixmatch, LyricFind), but only under a commercial
contract whose cost and caching terms must be read by the owner. Expect `displayOnly` or `noStore`, never
`cacheable`. The only free synced source (LRCLIB) is not authorised. Coverage for the owner's catalogue
(downloaded MP3s, possibly obscure) is UNVERIFIED. So AL1b can lift quality for well-known songs, but it
cannot carry the automation requirement on its own. Transcription (AL3) remains necessary.

## 7. Cloud transcription alternatives (AL7; desk research only)

Nothing was uploaded and no account or key was used. Cost per song assumes 3.5 minutes (ESTIMATE).

| Service | List price | Per song | Per 1,000 songs | Data terms (summary) | Lyrics quality evidence |
|---|---|---|---|---|---|
| OpenAI `gpt-4o-mini-transcribe` / `whisper-1` | $0.003 / $0.006 per min ([pricing](https://developers.openai.com/api/docs/pricing)) | $0.011 / $0.021 | $10.50 / $21 | API data not used for training by default ([your data](https://developers.openai.com/api/docs/guides/your-data)); "Customer … owns all Output" ([agreement](https://openai.com/policies/services-agreement/)) | Whisper-class (large-v2/v3 Jam-ALT 28–38 % WER, §5.1) |
| Groq `whisper-large-v3-turbo` | $0.04 per hour ([docs](https://console.groq.com/docs/speech-to-text)) | $0.002 | $2.33 | Terms not reviewed in depth (UNVERIFIED) | Same model as local turbo |
| Deepgram Nova-3 | $0.0043 per min ([pricing](https://deepgram.com/pricing)) | $0.015 | $15 | Not reviewed in depth | None for lyrics |
| AssemblyAI Universal-2 | $0.15 per hour ([pricing](https://www.assemblyai.com/pricing)) | $0.009 | $8.75 | Training policy UNVERIFIED | None for lyrics |
| ElevenLabs Scribe | $0.20 per hour ([pricing](https://elevenlabs.io/pricing/api)) | $0.012 | $11.67 | Not reviewed | None for lyrics |
| Google STT (Chirp), dynamic batch | $0.003 per min ([pricing](https://cloud.google.com/speech-to-text/pricing)) | $0.011 | $10.50 | Logging terms UNVERIFIED | None for lyrics |
| AWS Transcribe | $0.006 per min at volume; tier-1 often $0.024 (UNVERIFIED) ([pricing](https://aws.amazon.com/transcribe/pricing/)) | $0.02–0.08 | $21–84 | Not reviewed | None for lyrics |
| **AudioShake** (lyrics transcription + alignment) | 1 credit per minute each for transcription and alignment, rounded up ([billing](https://developer.audioshake.ai/billing.md)); USD per credit UNVERIFIED; secondary AWS Marketplace listing about $1/min transcription, $0.10/min alignment ([listing](https://aws.amazon.com/marketplace/pp/prodview-ftko37es5f4vw)) | about $4.40 (ESTIMATE) | about $4,400 (ESTIMATE) | Not reviewed | **Best published lyrics WER: 16–17 % on Jam-ALT** |

**Rights.** Whoever owns the "output" under a provider contract, the words are the songwriters'
copyright. Cloud transcription changes nothing about how Sonus may back up or sync the text (§8.4).
**Privacy.** The whole recording leaves the device. That needs explicit, revocable, off-by-default
consent per R-AL req. 11. Retention and deletion must be confirmed per provider before any decision.

**Assessment.** General cloud ASR is cheap (about $2–21 per 1,000 songs) but is the same Whisper-class
technology, so it buys speed, not much accuracy. The one service that is clearly more accurate on lyrics
(AudioShake) costs about 200× more and has no public consumer pricing. AL7 is therefore not justified by
accuracy for the general engines. It is a fallback for speed or for devices that cannot run local models.

## 8. Fit with Sonus (verified in code at `40588a6`)

### 8.1 Getting PCM

- **The decode channel exists but does not offer 16 kHz today.**
  - `android/app/src/main/kotlin/com/sonus/sonus_next/audiodecode/` decodes with `MediaCodec` and down-mixes to
    mono with `MonoResampler`. That is a polyphase windowed-sinc resampler for any integer rate pair.
  - `AudioDecodeChannel` accepts only `targetSampleRate` 11025 or 22050 (`SUPPORTED_TARGET_RATES`,
    `AudioDecodeChannel.kt:279`), and refuses anything else with "The analysis rate must be 11025 or
    22050 Hz."
  - Whisper and the CTC aligners need **16 kHz mono float PCM**. Supporting it is a small change: add
    16000 to the allowed set. The resampler math is rate-generic.
  - At 44.1 → 16 kHz the reduced ratio is 441:160, so there are 160 output phases. That is well within
    the resampler's polyphase table limits (`MAX_PHASES` 4096, `MAX_TABLE_TAPS` 2^20). At 48 → 16 kHz
    there is 1 phase. This must be confirmed in a JVM test when implemented.
- **Do not stream PCM to Dart.**
  - The channel posts `FloatArray` chunks to Dart through an `EventChannel`. That suits analysis, but a
    4-minute song at 16 kHz is about 3.8 M samples (15 MB as float).
  - Whisper must run natively anyway (JNI/C++). So AutoLyrics should get a **native-to-native path**: the
    Kotlin decode job feeds a native ring buffer or a temporary 16 kHz file in app cache. Dart only
    orchestrates and receives text and timings.
  - The temporary file must be deleted after the job. It is derived audio, never backed up.
- **Reuse the identity rules.** `TrackSourceResolver` and the F1 cache identity (path, size, mtime,
  signature) let a result be tied to the exact recording, and stale results be detected when the file
  changes.

### 8.2 Scheduling: D6 amendment proposal

D6 forbids library-wide and charging/idle batch analysis. AL4 needs a narrow, explicit amendment.

> **D6-A (proposed).** AutoLyrics may process **newly imported songs that have no lyrics**, in the
> background, only when **all** of the following hold: the device is charging (or above 80 % battery and
> the owner chose "also on battery"); the screen is off or Sonus is not in the foreground; nothing is
> playing in Sonus; and the device is not thermally throttled. Jobs run one at a time, can be cancelled,
> and stop when playback starts. Each song has a run budget (for example 5 minutes of wall time). Every
> outcome is recorded (generated, withheld as unreliable, skipped as instrumental, failed), so nothing is
> retried in a loop. A **bounded backlog** of existing songs without lyrics (for example at most 25 per
> night) is a separate opt-in. Fusion and track analysis (F1-2) keep priority. AutoLyrics never runs
> during playback-critical work.

- **Android mechanism (ESTIMATE of fit).**
  - Use WorkManager with `setRequiresCharging(true)` and `setRequiresDeviceIdle(true)`, or a
    battery-not-low constraint for the on-battery option.
  - The job must be resumable: Android stops long work, typically after about 10 minutes for a worker.
  - Whisper processes 30 s windows, so a song can be checkpointed per window.
- **On-demand path (optional, owner decision).** "Generate lyrics now" from the Full Player's empty
  state, for one song, with visible progress, while not playing. It never runs automatically during
  playback.

### 8.3 Storage through existing provenance

- **What already fits.** `LyricsSource.generated` with per-text confidence (`plain_confidence`,
  `synced_confidence`) and lowest precedence already exists (`lib/core/lyrics/lyrics_provenance.dart`).
  So a user edit, embedded, sidecar or provider text always wins, and regeneration replaces only
  generated text. No new authority is needed.
- **Gap 1: per-line uncertainty.**
  - Confidence is one number per text. R-AL says uncertain **lines** must be withheld or marked.
  - Options:
    - (a) withhold uncertain lines from the stored LRC (simplest; no schema change);
    - (b) a marker inside the LRC, for example a metadata tag, that the Full Player renders differently;
    - (c) a versioned migration adding a per-line confidence column or a JSON sidecar column.
  - Recommendation: (a) for v1. Reconsider (c) with AL5/AL6.
- **Gap 2: generated text is portable today.**
  - `LyricsRows.portable` blanks only **provider** text with a `displayOnly` licence.
  - Generated text would therefore travel into backups and cloud sync unless AL1/AL3 add a rule. See the
    policy decision in §10.
- **Status per song (AL1).** none / pending / generated (confidence) / withheld (unreliable) / skipped
  (instrumental) / failed. Store it with the analysis-cache identity, so a file change invalidates it.
  It needs a small versioned table (migration) or a column on `track_lyrics`. That is an AL1 design
  decision, not an AL0 one.

### 8.4 Backup and sync of generated text (owner decision)

| Option | Effect | Trade-off |
|---|---|---|
| **G1: local only (recommended)** | Treat generated text like `displayOnly`: stored on this device, never in backups or cloud. A restore or new device regenerates it. | Safest on copyright: no copy of the lyrics leaves the device. Costs compute again after a restore. |
| G2: backup only, no cloud sync | Generated text goes into local/encrypted backups the owner controls, not to Sonus cloud. | Faster restore; still a copy outside the app. |
| G3: like any other text | Backed up and synced. | Simplest; a third-party copyrighted text ends up in the cloud archive. Not recommended. |

A user **correction** of generated text becomes a user edit (L3), and user edits already follow the
existing rules. The owner should decide whether an edit of a generated text inherits G1, or becomes
portable like other user edits.

### 8.5 APK size vs on-demand model download

| Model (whisper.cpp q5) | File | Fits in APK? |
|---|---|---|
| tiny.en | 32 MB | Yes, but too inaccurate (§3) |
| base.en | 60 MB | Possible, still too inaccurate |
| small.en | 190 MB | Over the 150 MB base-APK limit on Play (asset pack needed); fine for a sideloaded APK, but triples its size |
| large-v3-turbo | 574 MB (q5_0) | No: download on demand |

- **Recommendation: on-demand download** of one model after the owner enables AutoLyrics.
  - Show the size, require Wi-Fi by default, verify a pinned SHA-256, store it in app-private storage
    and allow deletion.
  - The native runtime (whisper.cpp, about 1–2 MB per ABI for arm64 only, ESTIMATE) ships in the APK.
- **Privacy note.** The download reveals only that a model was fetched; no audio leaves the device.
- **Owner decision.** The host must be named, for example Hugging Face or the Sonus release storage.

### 8.6 Battery and thermal (needs the device)

- **No ASR-specific sustained-load study on phones was found.**
- **General on-device ML evidence:**
  - Galaxy S24 Ultra: LLM throughput fell about 22 % by the 20th iteration under sustained load, and the
    battery dropped 7 % over the run ([arXiv 2603.23640](https://arxiv.org/html/2603.23640)).
  - Xiaomi 14 Pro (8 Gen 3): "only a few consecutive inference runs are sufficient to trigger CPU
    frequency reduction", with frequency "nearly halved" over long runs
    ([arXiv 2410.03613](https://arxiv.org/html/2410.03613v5)).
  - A whisper.cpp user reports the phone CPU path is slower when hot
    ([pickscribe #112](https://github.com/pickforge/pickscribe/issues/112)).
- **ESTIMATE.** Several minutes of all-core CPU inference per song will heat the phone and throttle. That
  is why D6-A runs while charging and idle, one song at a time, with cool-down and a thermal-status check
  (`PowerManager.getCurrentThermalStatus`).

## 9. Unverified until the phone, and a proposed device benchmark

**Not verified (needs the S26 Ultra):**
- real time per minute of audio for each model, on CPU (arm64 NEON) and on the GPU (Vulkan/OpenCL);
- whether whisper.cpp's newer Hexagon (NPU) backend works on this phone, and how fast it is;
- RAM peak under Android, and whether the low-memory killer intervenes;
- sustained throttling over 5–10 songs, battery drain per song, skin temperature;
- interaction with playback: audio glitches, UI jank (INP), and Fusion/F1-2 analysis contention;
- `MediaCodec` decode to 16 kHz at full speed;
- the result on the **owner's own library** (genres, languages, rap, mastering). JamendoLyrics is
  independent music, mostly English pop/rock.

**Proposed device benchmark.** This is for a future consolidated QA session. It needs explicit owner
authorisation and must follow the device QA rules: no system-settings changes, no rotation, Sonus-only.
1. Build a **debug-only benchmark harness**, not shipped. It is a separate debug activity or
   instrumentation test that bundles whisper.cpp (arm64-v8a) and reads models from app-private storage
   pushed for the session.
2. Use the 6 JamendoLyrics songs from the host subset (§3), pushed as files. Do not use the owner's
   library audio for the timing benchmark. Owner-library songs are only used read-only, in a later
   accuracy step, if the owner agrees.
3. Per model (base.en, small.en q5_1, large-v3-turbo q5_0; Q8 variants if time allows), CPU at 4 and 6
   threads, greedy and beam 5, record:
   - wall time per song;
   - peak PSS (`dumpsys meminfo`);
   - battery % and `dumpsys battery` temperature before and after;
   - thermal status;
   - CPU frequency trace.
4. Run 10 songs back-to-back with small.en to measure sustained throttling.
5. Repeat one run on Vulkan/OpenCL/Hexagon if the build supports them. Note any crashes; Vulkan has
   been reported to crash on a Snapdragon phone ([pickscribe #112](https://github.com/pickforge/pickscribe/issues/112)).
6. Run one song while Sonus plays another, to check for audio dropouts and jank. Do this only to
   characterise the cost, because D6-A forbids it in production.
7. Compare the transcripts with the host transcripts. They should be nearly identical, since it is the
   same model and decoder. This confirms that the host accuracy numbers transfer.

**Pass criteria (proposal).**
- small.en finishes a 4-minute song in ≤ 4 minutes (RTF ≤ 1.0) on CPU while charging, with peak
  RAM ≤ 1 GB.
- No dropouts in Sonus playback during step 6.

## 10. Proposed owner decisions

| # | Decision | Proposal | Alternatives |
|---|---|---|---|
| O1 | Model and runtime | **whisper.cpp (MIT) + Whisper `small.en` q5_1 (MIT, 190 MB)**, on-device CPU, called through a small Sonus-owned JNI bridge. Keep the dependency surface minimal; do not adopt a GPL plugin. Add multilingual `small` q5_1 later if the library needs it | `whisper_ggml` (MIT Flutter plugin) to save JNI work; sherpa-onnx (Apache-2.0) if a CTC aligner is added; Qualcomm NPU Whisper after the device session |
| O2 | Vocal separation | **No** on-device separation. Use Silero VAD (bundled with whisper.cpp) for voice-activity gating | Revisit only if a licensed, phone-class separator is shown to cost < 0.2× real time |
| O3 | Confidence thresholds (v1, recalibrate) | Song: withhold if mean word p < 0.85 or < 20 words. Loop: drop runs of ≥ 6 identical segments. Lines: withhold if mean p < 0.5. AL2: withhold timing if < 50 % of known words are anchored. Withheld songs show "Lyrics couldn't be generated reliably" and keep the manual L1–L3 fallbacks | Stricter p ≥ 0.88: 13/20 songs kept, 1 bad song left |
| O4 | Quality bar for §11 item 6a | On host evaluation sets, among songs **shown**: median song WER ≤ 30 %; ≥ 85 % of lines within 1 s; ≤ 2 invented words per minute of non-vocal audio; no lyrics on fully instrumental tracks; every generated text labelled "Generated" | Raise the bar to "accurate", which today only the paid cloud option approaches (O7) |
| O5 | Generated text in backup/sync | **G1: local only** (treated like `displayOnly`). Needs a rule in `LyricsRows.portable`, which blanks only provider `displayOnly` text today | G2 backup-only; G3 portable |
| O6 | D6 amendment | **D6-A** as worded in §8.2: new imports only, charging + idle, one at a time, cancellable, budgeted, never during playback; backlog opt-in and bounded | On-demand "Generate now" for one song only |
| O7 | Cloud fallback (AL7) | **Not now.** Document AudioShake-class lyrics transcription as the only accuracy upgrade (about $4.40/song ESTIMATE), behind explicit per-upload or per-library consent, off by default, after a terms and retention review | OpenAI/Groq/Deepgram: cheap (about $2–21 per 1,000 songs) but not more accurate than local |
| O8 | Provider under D5 (AL1b) | **Ask Musixmatch and LyricFind for terms** (pricing, caching, display duties), with off-by-default consent; map them to `displayOnly`/`noStore` | Use no provider in 1.7. **Do not** treat LRCLIB as authorised |
| O9 | Model delivery | On-demand download (Wi-Fi, pinned SHA-256, deletable); runtime arm64-only in the APK | Bundle base.en (60 MB) only as an inferior offline default |
| O10 | Device benchmark session | Authorise the §9 session in the next consolidated QA window | — |

## 11. Bottom line

- **Automation.** Fully automatic synced lyrics are feasible on a flagship phone today. AutoLyrics can
  meet the automation goal of R-AL with no manual step.
- **Accuracy.** The quality ceiling of open, phone-sized models on sung vocals is draft level. With
  small.en, measured on the host:
  - about 70 % of sung words are right on average;
  - roughly half of songs are good (≤ 30 % WER) and about one in six is poor (> 50 %);
  - some songs fail outright.
- **Timing.** Line timing is good where words are recognised. Word timing is not ready.
- **Invented text.** Invented text does happen and must be suppressed structurally (VAD, loop detection,
  song gate, labelling), not trusted to probabilities.
- **Phone cost.** The cost should be about a minute of compute per song (ESTIMATE). That is acceptable
  under charging and idle scheduling.
- **Alignment of existing text (AL2)** is the most accurate first win.
- **Licensed lyrics (AL1b)** and **specialised cloud transcription (AL7)** are the only routes to
  near-official accuracy. Both have contractual or privacy costs the owner must accept explicitly.

## 12. Owner decisions (2026-12-14)

These supersede the proposals in §10 where they differ.

| Decision | Ruling |
|---|---|
| O1 | **Approved conditionally.** whisper.cpp with `small.en` is the research and development baseline. The licences of all code and model weights must be verified before distribution. |
| O2 | **Approved.** No heavy on-device vocal separation. Investigate lightweight voice-activity detection and hallucination suppression. |
| O3 | **Not yet approved.** Document the exact thresholds, how they were calibrated, and their false-acceptance and false-rejection behaviour. Never claim they reliably identify incorrect lyrics without validation. |
| O4 | **Draft-quality development approved; final acceptance not approved.** A ~31% word error rate is not satisfactory for the final experience. The core requirement is not lowered. The 30% figure is an interim experiment criterion, never the release standard. Draft results are visibly distinguished, unreliable output is suppressed, and better-accuracy approaches keep being evaluated. |
| O5 | **Approved.** Generated lyrics stay on the device by default and are explicitly excluded from cloud sync and backups unless separately authorised. User-created lyrics and existing provenance rules are preserved. |
| O6 | **Approved conditionally.** Automatic transcription runs only when enabled, while charging and idle, one recording at a time, never competing with playback, with pause, cancellation and resource safeguards. Background execution is not assumed reliable until Android device QA proves it. |
| O7 | **Research only.** No uploading of recordings, external processing, recurring costs or paid APIs without explicit approval. |
| O8 | **Approved for licensing research.** Investigate Musixmatch and LyricFind; integrate nothing without valid authorisation and confirmed terms. |
| O9 | **Approved.** Optional on-demand model delivery, with download integrity verification, clear storage requirements and removal. |
| O10 | **Deferred.** No phone interaction until the consolidated device QA session is separately authorised. |

**Quality tiers, used in every AutoLyrics status and report:**
1. **Experimental transcription:** the current model's output. It is labelled as a draft and gated, never presented as correct.
2. **Technically functional synchronisation:** timing that works, either for existing authorised or user lyrics (AL2) or for draft text.
3. **Production-quality automatic lyrics:** the final requirement, accurate synchronised lyrics for imported music without finding, typing or timing anything by hand. It is **not yet met**.

The Windows host measurements in §3 are host numbers. They are never to be presented as phone benchmarks.


## 13. Owner decisions, round 2 (2026-12-14), and how they are applied

| Decision | Applied |
|---|---|
| A listener's correction of generated lyrics stays portable through authorised backups and sync. | `LyricsRows.isDeviceLocal` is about the source only: a corrected text has the source `user` and travels like any user edit. |
| Provider lyrics and the source priority are never overwritten automatically while D5 is open. | `MissingLyricsDetector` never asks for timing or transcription over provider text; `LyricsRows.merge` keeps the source ranking for every generated result. |
| Lyrics the listener deliberately cleared are never regenerated automatically. | A cleared text is final for detection: no status row, no job. |
| Uncertain lyrics stay as unsynchronised text instead of being discarded. | The generated synced text starts with a `[sonus-aligned:v1/<fingerprint>/<lines>]` tag naming the timed lines of the plain text. The player (`AlignedLyricsText.merge`) shows every line of the plain text in order, timing only those lines; an untimed line is shown in place, is never the current line and cannot be tapped. If the plain text changed after alignment, the player shows the timed lines alone, as before. |
| Section labels and repeat indicators are kept without invented timestamps. | They are lines of the plain text, shown in place with no time. |
| When AutoLyrics is first enabled, a deferred, resumable inventory of existing songs may run; no transcription batch starts automatically. | `AutoLyricsInventoryScan`: `begin()` only records the request; `resume()` examines songs a page (200) at a time in id order, saves its place after every page (device-local SharedPreferences), can pause between pages and never repeats a finished scan. It only records needs. Wiring it to an AutoLyrics setting waits for that setting (AL4/AL5, wording for approval). |
| Keep the stricter synchronisation thresholds until wider evidence. | `LyricsAlignmentThresholds.v1` is unchanged. |
| The Settings wording "Generated lyrics and their status" is approved. | Already in the backup-coverage list. |

Visible draft labelling (O4) for generated lines is AL5 work: its wording and design are proposed for approval before it ships.

## 14. Background-work safeguards (O6, D6-A), as built

Required by the owner before automatic background transcription is enabled in production
(2026-12-14). All of it is host-tested only; **nothing about background execution on the phone is
verified** until device QA, and no platform binding of the device signals exists yet.

| Safeguard | Built | Where |
|---|---|---|
| Runs only when enabled, charging and idle; not on battery saver, during playback or when thermally throttled | Yes | `work/auto_lyrics_work_policy.dart` |
| One song at a time; pause, resume, cancel one, stop all | Yes | `work/auto_lyrics_work_queue.dart` |
| Outcomes never retried; a cancelled song is an outcome; stopping all returns songs to waiting | Yes | same |
| **Per-song run budget**: 5 min wall time per run; the job and the engine are asked to stop and nothing partial is stored. A timeout is a **distinct, retryable reason** (`timeLimit`, `AutoLyricsStatus.isTimedOut`), not a transcription failure. It is never retried automatically (no retry policy is approved); the listener's explicit retry (`requestRetry`) queues it again. Existing lyrics and results are untouched | Yes | `work/auto_lyrics_work_budget.dart`, queue, status store |
| **Cool-down**: 2 min after every job; 15 min after a time limit; not cut short by resume | Yes | same |
| **Cooperative engine cancellation**: `AsrRequest.shouldStop`, checked by the engine between windows (whisper.cpp abort callback), ending in `AsrCancelled` with nothing stored | Yes: the whisper.cpp engine stops through its abort callback; host-tested (0.42 s after the request). See `SONUS_1_7_AUTOLYRICS_AL3_ENGINE.md` | `alignment/asr_word_timestamps.dart`, `alignment/auto_lyrics_alignment_job.dart` |

The timeout is stored as `state = failed` with `failure_code = timeLimit` because the `state` CHECK
(schema v57) has no separate value and adding one needs a table-rebuild migration, which is gated.
Everything that reads the status tells a timeout apart through `isTimedOut`; the AL5 wording for it is
part of the AL5 approval.

The budget and cool-down values are provisional engineering defaults, to be calibrated by the device
benchmark (§9). An engine that ignores `shouldStop` cannot be forced to stop from Dart; the queue then
starts no other song until it returns, so one-at-a-time still holds.

# Sonus 1.7 — Roadmap audit at `70b1bb35`

Audit date 2026-12-16. Branch `app-update-1.7-audio-lab` at `70b1bb35` (= frozen QA build source
`7bd5c9e6` plus one docs commit). Read-only audit: code, tests and docs were read; nothing was run,
built or installed, and no phone was used.

Sources: `SONUS_1_7_IMPLEMENTATION_PLAN.md` (§0–§21), `SONUS_1_7_DECISIONS_D3_A6_AL5.md` (§7–§9
binding), the AutoLyrics, F6, gap-audit, feasibility and device-QA documents in this folder. Each
"Done" below was checked against code and tests on the branch, not only against a record.

Status key: **Done** (code + tests found) · **Partial** · **Not started** · **Deferred** (by an owner
decision) · **Device** (computer work done; the remaining check needs the phone). "Host" means
verified only on the Windows computer.

---

## 1. Per-ticket status

### 1.1 Fusion engine track (F0–F8)

| Ticket | Status | Evidence / gap |
|---|---|---|
| F0-1 decode channel | Done, device-accepted | `SONUS_1_7_F0_1_DEVICE_QA.md` (2026-12-13) |
| F0-2 analysis core | Done, device-accepted | `SONUS_1_7_F0_2_ANALYSIS_CORE.md` §9 |
| F1-1 cache v55 | Done | plan §15; `lib/core/audio/analysis_cache/` |
| F1-2 track analysis service | Done (host) · Device | `lib/features/player/application/services/track_analysis/`; tests in `test/features/player/application/services/track_analysis/`. Background/locked-screen analysis unverified (§18.4 Pkg 1 items 1–11) |
| F2-1 mix engine PoC | Done (host) · Device | `android/app/src/main/kotlin/com/sonus/sonus_next/mix/` (`MixerBus`, `DeckAudioSink`, `SonusMixEngine`); `MixerBusTest.kt`. Exit criteria "zero underruns on the phone", CPU, 30-min battery: unverified |
| F2-2 mixer DSP | Done (host) | `MixDspTest.kt` (EQ, limiter, resampler) |
| F3-1 native single-deck engine | Done (host) | `lib/features/player/data/engines/native_mix/native_mix_audio_player.dart`, `SonusMixPlayer.kt`; `native_mix_audio_player_test.dart`, `MixPlayerChannelTest.kt` |
| F3-2 focus / noisy / interruptions | Done (host) | `InterruptionPolicy.kt` + `InterruptionPolicyTest.kt`; noisy test in `native_mix_audio_player_test.dart` |
| F3-3 restoration + Android Auto parity | Partial · Device | Only via the F3-4 transplant; no native-specific Auto test; real Auto/DHU never run |
| F3-4 regression transplant | Done (host) | `--dart-define=SONUS_NATIVE_MIX_TRANSPLANT=true`; 1,824/0 at `88191474` (plan §21.8) |
| Native engine as default (D4 gate) | Not started (gated) | `playback_engine_selection.dart`: just_audio unless `SONUS_PLAYBACK_ENGINE=nativeMix`. **No runtime fallback** if the native engine fails to start (plan §18.3a; contradicts the §1.6 kill-switch design) |
| F4-1 Audio & Playback page + Full Player shortcut | Done | `lib/features/settings/presentation/pages/playback_settings_page.dart`; guard tests; `test/features/player/f4/` |
| F4-2 crossfade | Done (host) · Device | `domain/transitions/crossfade_planner.dart` + test (15). No gapless toggle: native is always gapless (engineering choice, §18.3b) |
| F4-3 silence trimming (S-A6) | Done (host) · Device | `silence_window_policy.dart` + test (24); engine windows via Media3 clipping (`MixTransition.kt`); off by default. "Keep silence" exemption is a data field only, always `false` (no UI, no storage) |
| F4-4 loudness levelling | Done (host) · Device | plan §18.3b; `test/features/player/f4/audio_effects_test.dart` |
| F4-5 EQ presets | Done (host) · Device | same |
| F5-1 Fusion planner v1 | Done (host), wired | `fusion_planner.dart` + `fusion_planner_test.dart` (28) + property test (3 × 4,000); wired by `AnalysisTransitionPlanner` (`application/services/transitions/analysis_transition_planner.dart`) via `deviceTransitionPlanner` in `device_track_analysis.dart` and `playback_scope.dart:231-238` |
| F5-2 continuity / intentional silence / live | Done (host) | `transition_protection.dart` + test (17). Title-only live detection; no gapless-tag import |
| F5-3 mid-transition robustness | Partial | D3 tests T4–T14 cover Next, Previous, seek, pause, focus loss, ducking, decode failure, app kill. **Not explicitly tested mid-overlap:** queue edit/removal of either entry, choosing another entry, shuffle toggle, becoming-noisy/Bluetooth drop, media-session metadata flip at C |
| F5-4 quality evaluation round 1 (§9) | Not started · Device | No Layer 1 rendered-pair harness; Layer 2 listening panel and Layer 3 trial not run |
| F6-1 onset + tempo | Done (data only, off) | `lib/core/audio/analysis/rhythm/`; synthetic evaluation only; off unless `SONUS_RHYTHM_ANALYSIS=true` |
| F6-2 beat grid | Done (data only, off) | `beat_tracker.dart`; `rhythm_evaluation_test.dart` |
| F6-3 downbeats / phrases | Done (data only, off) | `meter_analysis.dart` |
| F6-4 `beatMix` | Not started | `TransitionKind` has no `beatMix` (`transition_plan.dart:94`); `fusion_planner.dart:115` "F6 rhythm is not used" |
| F6-5 EQ bass-swap in transitions | Not started | Only in the debug PoC (`lib/debug/mix_poc/`, `SonusMixEngine.kt`); mixer EQ supports it |
| F6-6 vocal-likelihood + overlap guard | Not started | `vocal_likelihood` column reserved in v55; no heuristic |
| F6-7 quality evaluation round 2 | Not started · Device | Depends on F6-4..6 and listening |
| F8 manual pair editor | Not started (optional) | No `fusion_pair_rules`; Audio Lab "Transitions" card is "Coming later" |

### 1.2 Studio, navigation, lyrics (S, N, L)

| Ticket | Status | Evidence / gap |
|---|---|---|
| S1 schema v56 | Done | `lib/core/database/schema/studio_schema.dart`; `test/core/database/studio_schema_migration_test.dart` (backup, restore, merge, sync exclusion) |
| N1 navigation | Done | plan §16.3; header/dock tests; baselines re-recorded with approval (`394f2a1b`) |
| S2 waveform | Done (host) | `studio_waveform_view.dart` + test. Only songs already analysed while playing (MP3, unchanged file) have a waveform (D6) |
| S3 Song Highlights | Partial | CRUD pages + tests (`song_highlights_page.dart`). **Replay unavailable** (`UnavailableStudioPreviewPlayer`); `is_preferred_preview` has no consumer |
| S4 Audio Edits | Partial | CRUD, fades, gain, signature warning (`audio_edits_page.dart`, `audio_edit_editor_page.dart`). **No live preview; default edit never played** (`just_audio_playback_engine.dart:989` sends `audioEditId: null`; `AnalysisTransitionPlanner` never sets `audioEdit`) |
| S5 rendered export | Deferred | Plan §2/§10 |
| L1 offset on read | Done | `track_lyrics_row_mapper.dart`; `track_lyrics_row_mapper_test.dart` |
| L2 timing control | Done | Lyrics page "Adjust timing"; plan §16.2 |
| L3 import + editor | Done | `sqlite_lyrics_editing_repository_test.dart`, lyrics page tests |
| L4 tap-along sync | Not started | No code; "Lyrics Studio" card is "Coming later" (`audio_lab_page.dart:51-57`) |
| L5 export .lrc/.txt | Not started | No code; `BackupDocumentChannel.createDocument` reusable (`backup_document_exporter.dart:43-65`) |
| L6 embedded FLAC/Vorbis/MP4 lyrics | Not started | Only `lib/features/import/application/lyrics/id3_lyrics_reader.dart` |
| L7-R online lyrics research | Partial (research) | AL0 report §6 (desk research; provider terms unverified); D5 provider decision open |

### 1.3 AutoLyrics (AL0–AL7)

| Ticket | Status | Evidence / gap |
|---|---|---|
| AL0 feasibility | Done | `SONUS_1_7_AUTOLYRICS_AL0_FEASIBILITY.md`; O1–O10 decided |
| AL1 detection + status (v57) | Done (host) · Device | `missing_lyrics_detector.dart`, import hook `library_import_service.dart:59`, `auto_lyrics_inventory_scan.dart`; tests in `test/core/lyrics/auto_lyrics/` |
| AL1b authorised-source retrieval | Deferred (D5) | No provider; no network lyrics code |
| AL2 alignment of trusted text | Done (host) · Device | `alignment/lyrics_aligner.dart`; thresholds v1 **not approved (O3)**, calibrated on 20 host songs |
| AL3 transcription | Done as tier-1 draft | whisper.cpp `small.en` q5_1 (`android/app/src/main/cpp/`), `transcription_gate.dart`. ~31 % host WER; **not release quality (O4)** |
| AL4 automatic processing of new imports | Done (host) · Device | `auto_lyrics_service.dart` (O6 queue, cutoff, existing-library opt-in). No WorkManager/foreground job: background execution unverified |
| AL5 labels, states, settings, model download | Done (host) | `widgets/auto_lyrics/`, `auto_lyrics_settings_page.dart`, `engine/asr_model_store.dart`; round-3 wording built (`7bd5c9e6`). Real Hugging Face download never performed |
| AL6 word-level timing | Not started (not scheduled) | Advanced goal only |
| AL7 consented cloud processing | Not started (O7: research only) | No code; needs owner decision |

### 1.4 Accounting and car playback

| Item | Status | Evidence / gap |
|---|---|---|
| D3 R-1..R-14, schema v58 ending records | Done (host) | `playback_session_ending_schema.dart`, `sqlite_playback_session_ending_repository.dart`; `test/features/analytics/d3_listening_accounting_test.dart` (T1–T33 + regressions), `d3_ending_kinds_test.dart`, `playback_session_ending_schema_migration_test.dart`; Kotlin `MixTransitionTest.kt` |
| Handoffs out of completion/skip denominators | Done (host) | `2f8326a2`; `analytics_behavior_metrics_handoff_test` |
| R-8 Audio Edit accounting (`editEnd`) | Done on a fake only | T26 uses a fake engine; the queue never plays edits |
| R-9 non-counting previews | Done by absence | No preview player exists; guard tests T23/T24 |
| 6b one logical player / media session above the engine | Done (architecture, host) | `SonusAudioHandler` unchanged above `PlaybackEngine`; transplant run |
| 6b focus (calls, nav prompts, assistants), noisy | Done (host) · Device | `InterruptionPolicy.kt`; ducking as bus master gain (§21.1) |
| 6b Bluetooth car, steering wheel, Auto browse, wired/USB | Device | Nothing car-specific changed; never run with the native engine |
| 6b metadata flips once at C on session/Auto | Partial · Device | Accounting tests assert one index move; no media-session or Auto test during an overlap |
| 6b no driver-facing editing | Done by construction | Browse catalog is library-only; no explicit guard test that Audio Lab never reaches Auto |

---

## 2. Acceptance criteria (§11)

| # | Met on the computer | Unmet | Device-only |
|---|---|---|---|
| 1 Native engine | Engine, focus, transplant 1,824/0; JVM DSP tests | Default switch (D4); **runtime fallback to just_audio missing** | Parity checklist §8, gapless real albums, underruns, Auto, restore |
| 2 Fusion v1 | Planner rules, guards, drop ceilings, property tests; wired to engine | §9 Layer 1 on rendered mixes; Layer 2/3 | Audibly distinct personalities; all listening |
| 3 Settings | Every automatic control is in Audio & Playback; shortcut tested | **With the default engine none of Crossfade/Fusion/skip silence/levelling/EQ is shown** (guard test enforces it): production users get none of them until the default switches | Playback continues on return |
| 4 Accounting | T1–T33, T15 invariant over random plans | — | 50 transitions / 20 mid-transition skips / 20 Highlight replays on the phone (replays impossible today: no preview player) |
| 5 Studio | Backup/restore, merge, deletion, sync exclusion, no file writes (`audio_lab_boundaries_test.dart`) | "Never create qualified plays from previews" is met only because previews do not exist | — |
| 6 Lyrics | Offset applied/adjustable, import, edit, precedence | **Export (L5)** | Picker, TalkBack, editor feel |
| 6a AutoLyrics | Pipeline detect → align/transcribe → label; user edits never replaced (store + page tests); instrumentals skipped; on-device only; consent before download | **Tier 3 (production-quality) not met** (O4: ~31 % WER); O3 thresholds unapproved; no authorised source (D5); hallucination rejection limited to loop/word-count/probability gates, no VAD (O2) | Phone speed, memory, heat; background reliability under O6 (charging + idle); real download; whether lyrics actually appear without user action |
| 6b Car | See §1.4 | Mid-overlap media-session tests | Almost all |
| 7 Navigation | Header order, 48 dp, 2× text, 320 dp tests | — | TalkBack, high-contrast on the phone |
| 8 Fusion vision | F6-1..3 analysis built and synthetic-evaluated | **F6-4/5/6 not implemented, F6-7 not run.** Criterion requires each capability "implemented and listening-evaluated" | Real-music accuracy, listening |
| 9 Quality gates | `flutter analyze` clean and batched regression 12,880/0 at `7bd5c9e6` (recorded) | Full suite at an RC; versionName still `1.6.0+1` (`pubspec.yaml:19`) | Device QA evidence archive |

---

## 3. Missing functionality and incomplete integrations

**Built but not wired, or settings/fields without effect**
1. **Planner inputs dropped at the seam.** `AnalysisTransitionPlanner._refOf` builds `TransitionTrackRef` with only song, file and duration. `playbackGainDb` (levelling), `sessionAnalysis` (non-MP3), `keepSilence` and `audioEdit` are always defaults, although `FusionPlanner` reads them (`fusion_planner.dart:465-506`). Consequences: with volume levelling on, Fusion's loudness-match and predicted-peak guards use un-levelled values (conservative for loudness, possibly optimistic for peak; the limiter remains the backstop); non-MP3 songs get no facts and therefore no plan (gapless); no test covers the gain path end to end. Computer-verifiable and fixable off-device.
2. **Audio Edit default** (`is_default`) is stored and shown only; playback never honours it (`audioEditId: null`). D3 R-8 is approved and tested on a fake, so the remaining work is queue/engine integration.
3. **Studio previews**: `AudioLabStudio.forDatabase` binds `UnavailableStudioPreviewPlayer` even in native-engine builds. Highlights cannot be replayed; edits cannot be auditioned.
4. **Preferred preview** (`is_preferred_preview`): no consumer anywhere.
5. **"Keep silence" exemption** (S-A6 §2.5): policy field exists, no storage, no UI.
6. **F6 rhythm data**: computed only with a build flag, read by nothing.
7. **Native engine kill switch**: build-time only; no runtime fallback.
8. **Audio Lab "Lyrics Studio" and "Transitions"** cards remain "Coming later".

**Missing functionality (approved scope)**
- F6-4 `beatMix`, F6-5 bass swap in Fusion, F6-6 vocal-overlap guard, F6-7 evaluation.
- L4 tap-along / per-line retiming, L5 export, L6 non-ID3 embedded lyrics.
- §9 Layer 1 objective harness on rendered pairs (true peak, short-term loudness continuity, unintended silence) and Layer 3 "flag this transition" action. Diagnostics exist (`SONUS_TRANSITION_PLAN` in `native_mix_audio_player.dart:955`, `SonusTransition` tag in `SonusMixPlayer.kt:784`).
- AutoLyrics: VAD / hallucination suppression beyond the gate (O2), O3 calibration on the owner's library, WorkManager or equivalent for reliable background work.

---

## 4. Release blockers (most severe first)

1. **Native engine not validated on a device and not the default.** Every 1.7 playback feature (crossfade, Fusion, skip silence, levelling, EQ) exists only in the native engine. Needs device parity QA (Block 1) and a D4 decision.
2. **No runtime fallback** to just_audio if the native engine fails to start (§1.6 design). Must exist before any default switch.
3. **Fusion quality (§9) unevaluated**: no Layer 1 on rendered mixes, no Layer 2 listening, no Layer 3 trial. Fusion v1 ships only if it passes (§6 F5-4).
4. **Criterion 8 unmet**: F6-4/5/6 not implemented, F6-7 not run. Owner condition §0.1: F6 "is implemented and listening-evaluated in 1.7 … not an optional cut".
5. **Criterion 6a unmet**: tier-3 AutoLyrics quality not reached (O4); O3 thresholds unapproved; background execution unverified.
6. **Accounting on device** (criterion 4) not run; mid-overlap queue edit, entry change, noisy and media-session cases lack explicit host tests.
7. **Car playback (6b)** entirely unverified with the native engine and transitions.
8. **L5 export missing** (criterion 6).
9. **Planner seam gap** (§3 item 1): levelling gain not passed to Fusion.
10. versionName `1.6.0`; RC full suite and archived device evidence (criterion 9).

---

## 5. Simulated-only coverage (explicit risk)

| Area | What the tests use | Not covered |
|---|---|---|
| Native engine Dart side | `SimulatedMixDeckPlatform`; transplant define | Real ExoPlayer, AudioTrack head reset on flush/seek (F3-5), Media3 clipping on real files |
| Mixer / transitions (Kotlin) | Generated buffers, JVM threads with random stalls | Phone CPU, underruns, real A2DP latency, heard-position accuracy of C, ≥250 ms pre-roll from slow `content://` |
| Focus, noisy, Bluetooth, Auto | `InterruptionPolicyTest`, simulated events | Calls, navigation prompts, assistants, car head units, DHU |
| Thermal / power signals | `DevicePowerReportTest`, fakes in `work_test_fakes.dart` | Whether `sonus/device_power` reports arrive, especially in background |
| ASR on real music | AL0/AL3 host runs on 20 JamendoLyrics songs; Dart tests fake `AsrWordTimestampProvider` | Owner's library, rap, non-English, instrumentals (none in the set), phone run time |
| Model download | Fake HTTP | Real Hugging Face fetch, metered-hotspot detection |
| Fusion musical quality | Synthetic energy profiles; 18-row matrix; property tests | Any real pair; every `FusionParameters` threshold is an engineering judgement |
| Rhythm analysis (F6-1..3) | Synthetic click/grid signals | Real music; main-isolate cost on the phone |
| Analysis on real files | F0-2 device-verified; F1-2 scheduling host-only | Background, locked screen, activity destroyed |
| Studio | SQLite + widget tests | Preview audio (does not exist) |

---

## 6. Audio Lab: unfinished non-destructive tools buildable off-device

| Tool | Off-device scope | Files | Needs phone for |
|---|---|---|---|
| **Studio preview player** (unblocks S3 replay, S4 audition) | Native-engine `StudioPreviewPlayer` over a dedicated non-counting path (no coordinator, no analytics; T23/T24 guards extended); main playback paused or untouched per an owner UX choice | `lib/features/audio_lab/application/studio_preview_player.dart`, `audio_lab_studio.dart`, new channel beside `method_channel_mix_deck_platform.dart`, `SonusMixPlayer.kt`/`MixerBus` | Audio, focus behaviour |
| **S4 default edit in playback** | Resolve the default edit per queued song into `PlaybackWindow` (start/end, fades) + gain + `audioEditId`; extend `_windowFor` (today it returns full unless skip silence is on); T26 on the real stack | `native_mix_audio_player.dart:535-575`, `transition_facts_resolver.dart`, `analysis_transition_planner.dart`, `sqlite_studio_repositories.dart` | Audible fades/clipping |
| **L5 lyrics export** | .lrc/.txt from the visible lyrics, via the existing create-document channel; generated text handling per O5 needs an owner rule | `backup_document_exporter.dart`, `lyrics_page.dart`, `track_lyrics_row_mapper.dart` | SAF picker |
| **L4 per-line retiming** | Structured per-line timestamp editor (no audio needed) saved through `saveUserEdit`; tap-along mode later rides the preview player | new `lib/features/audio_lab/presentation/pages/lyrics_studio_page.dart`; `sqlite_lyrics_editing_repository.dart`; Audio Lab "Lyrics Studio" card | Tap-along feel |
| **Keep silence exemption** | Storage (per song/album; additive migration or preferences) + switch in Track Studio; pass to `TransitionTrackRef.keepSilence` | `transition_facts_resolver.dart`, `analysis_transition_planner.dart`, Track Studio Audio Lab section | — |
| **Preferred preview consumer** | Define where it is used (owner decision); otherwise leave as data | `song_mark.dart` | — |
| L6 embedded lyrics | FLAC Vorbis-comment / MP4 `©lyr` readers on synthetic byte fixtures | `lib/features/import/application/lyrics/` | Low priority: owner library is MP3 |
| F8 pair editor | Only after F5 acceptance (plan §6); not recommended now | — | — |

---

## 7. Recommended next off-device work

1. Fix the planner seam (§3 item 1): pass levelling gain and session analysis into `TransitionTrackRef`, with a failing-first test through `AnalysisTransitionPlanner`. Changes Fusion decisions only when levelling is on; no accounting change.
2. Runtime fallback from the native engine to just_audio on start failure, with tests (blocker 2).
3. Host tests for the missing mid-overlap cases: queue edit/removal, choosing another entry, shuffle toggle, becoming noisy, and media-session metadata flipping once at C.
4. §9 Layer 1 offline harness: render planner output through `MixerBus` on generated or owner-supplied (uncommitted) pairs and measure true peak, 3 s loudness continuity and unintended silence.
5. F6-4..F6-6 behind flags (off by default), gated at tempo confidence ≥ 0.8, with planner property tests proving they never escalate and never exceed drop ceilings.
6. AutoLyrics hallucination rejection: an energy/VAD-based check from existing analysis, and a repeat/loop check across non-adjacent segments; evaluated on host transcripts; no threshold loosened.
7. Audio Lab: studio preview player, then the S4 default edit in playback, then L5 export and L4 per-line retiming.
8. Device QA readiness: a script that collects the evidence the plan lists (logcat filters, `run-as` extracts of `playback_sessions`, `playback_session_endings`, `qualified_plays`, `audio_analysis`, `auto_lyrics_status`), plus generated test-tone fixtures for transitions.

**Frozen QA build.** None of this audit changes code. APK `7bd5c9e6` / versionCode 503471 remains
the correct first device candidate. Any of the work above lands after it and needs a new QA build
(new versionCode and hash) after the initial device baseline.

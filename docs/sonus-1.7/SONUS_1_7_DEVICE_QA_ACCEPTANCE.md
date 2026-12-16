# Sonus 1.7 — Device QA acceptance criteria and runbook

Prepared 2026-12-16 for the consolidated session in `SONUS_1_7_DEVICE_QA_PLAN.md` (Blocks 0–8).
**Nothing here has been run on a phone.** The session starts only when the owner explicitly
authorises it. Build under test: the frozen QA APK `7bd5c9e6`, versionCode 503471, SHA-256
`7438b65f91efd924a1b7588c3e5e5a971132f7b977add6125b19837e9b020bc7` (plan §9). The tools are in
`tool/device_qa_1_7/` (see its README); they were tested offline only, against a fake adb.

Legend for "Judged by":
- **Auto** — `analyse_transitions.py` decides it (check name given). `unchecked` is never a pass.
- **Script** — a preflight/evidence script stops or refuses on its own.
- **Owner** — listening or on-phone judgment; the owner's rating is the result.
- **Operator** — I read it from a screenshot, the logcat or the database extract and record it.

Every block ends with `StopBlock`, which copies the QA database (two byte-identical copies via
`run-as`), extracts the block's rows (SELECT only, on the copy) and writes
`analysis-<stamp>/report.md` and `report.json` in the block folder. Analyser exit code 1 means a
check failed.

---

## 1. One-page runbook (minimum owner steps)

Owner steps are marked **[O]**. Everything else is one command per line, run by me.

```powershell
$t = 'C:\Projects\Sonus\worktrees\pkg9-qa-readiness\tool\device_qa_1_7'   # or the merged path
$serial = '<exactly as `adb devices` lists it>'
$E = "$t\Invoke-QaEvidence.ps1"; $P = "$t\Invoke-QaPreflight.ps1"
```

| Step | Command | Owner | Time |
|---|---|---|---|
| 0.1 | `$s = @(& $E -Action NewSession -Serial $serial)[-1]` | **[O]** phone unlocked, USB/Wireless debugging on, says "go" | 1 min |
| 0.2 | `& $P -Mode Snapshot -Serial $serial -SessionDir $s -Label before` | — | 1 min |
| 0.3 | `& $P -Mode Install -Serial $serial -SessionDir $s` (default dry run: checks the APK hash, records a read-only pre-install snapshot, prints the rollback pull and the install without sending them) | — | 1 min |
| 0.4 | `& $P -Mode Install -Serial $serial -SessionDir $s -Execute` | **[O]** confirms the install | 3 min |
| 0.5 | `& $P -Mode Compare -Before <identity-before-*.json> -After <identity-after-install-*.json>` | — | <1 min |
| 0.6 | `& $E -Action Launch -Serial $serial`; `StartBlock -Block 0 -Label about -Settings off`; screenshots `about`, `sound-settings`; `StopBlock` | **[O]** opens About and Sound settings | 3 min |
| 1 | `$b = @(& $E -Action StartBlock -Serial $serial -SessionDir $s -Block 1 -Label parity -Settings off)[-1]` … `& $E -Action StopBlock -Serial $serial -BlockDir $b` | **[O]** imports test songs; plays per §3 Block 1; another music app; unplug | 30 min |
| 2 | same with `-Block 2 -Label crossfade-6s -Settings crossfade -CrossfadeSeconds 6` | **[O]** rates 3 transitions in `owner-ratings.csv` (or aloud) | 20 min |
| 3 | three blocks: `-Block 3 -Label fusion-subtle -Settings fusion -Personality subtle`, then `balanced`, then `bold`. **Stop the block before changing the style.** | **[O]** plays the same 5 pairs per style and rates them | 40 min |
| 4 | `-Block 4 -Label skip-silence -Settings skipSilence -SkipSilence` | **[O]** listens to starts/ends | 15 min |
| 5 | `-Block 5 -Label levelling-eq -Settings off` (Crossfade, Fusion and Skip silence off; levelling and EQ do not write ending records) | **[O]** listens for steps/distortion | 10 min |
| 6 | `-Block 6 -Label endurance -Settings fusion -Personality balanced`; mid-way `-Action DeviceState -BlockDir $b` | **[O]** leaves the phone, screen off | 30 min |
| 7 | `-Block 7 -Label autolyrics -Settings off`; screenshots of each state | **[O]** confirms network; judges lyrics | 30 min |
| 8 | `& $P -Mode Snapshot -Serial $serial -SessionDir $s -Label close`; `Compare` against `before` | **[O]** keep or roll back Sonus QA | 5 min |

Screenshots at any point: `& $E -Action Screenshot -Serial $serial -BlockDir $b -Name <short-name>`
(refused unless Sonus QA is in front). If a database copy is refused because Sonus QA is writing,
pause playback and run `& $E -Action ExtractDb -Serial $serial -BlockDir $b`.

**Stop immediately** when: `Compare` reports any production difference ("STOP THE SESSION"); the
install script reports a signer, downgrade or in-place failure; a crash loop (`AndroidRuntime` lines
in `logcat-transitions.txt`); loud unexpected output; thermal status ≥ 3 (severe; the scripts warn);
the owner says stop.

---

## 2. Acceptance criteria per block

### Block 0 — Preflight (≈10 min)

| # | Criterion | Judged by | Evidence |
|---|---|---|---|
| 0.1 | Production identity recorded: versionCode, versionName, first-install, last-update, signer digests, code path | Script | `00-preflight/identity-before-*.json` |
| 0.2 | Sonus QA identity recorded; installed QA APK pulled for rollback and hashed | Script | `rollback/qa-installed-base-*.apk` + `.json` |
| 0.3 | Battery, charging, thermal status, free `/data` recorded | Script | snapshot JSON |
| 0.4 | APK to install has SHA-256 `7438b65f…bc7`; otherwise nothing is installed | Script (refuses) | console |
| 0.5 | Install is in place: versionCode becomes 503471, QA first-install time unchanged; no downgrade/reinstall; `Success` | Script (stops) | `identity-after-install-*.json` |
| 0.6 | Production identical before and after the install (every field) | Script (`Compare`, "STOP THE SESSION") | `compare-*.json` |
| 0.7 | About shows commit `7bd5c9e6`; Sound settings show Crossfade, Fusion, Skip silence, all off | Operator (screenshots) | `screenshots/` |

Pass: all seven. 0.4–0.6 failures stop the session.

### Block 1 — Native playback parity, everything off (≈30 min) — go/no-go for the native engine

| # | Criterion | Judged by |
|---|---|---|
| 1.1 | Continuous album in order: no gap, no click at boundaries | Owner |
| 1.2 | Queue, shuffle, Repeat One/All, Next, Previous, queue edits while playing; notification and lock screen match the app | Owner + Operator (screenshots) |
| 1.3 | Pause/resume; 10 min screen off and in background: still playing, no dropouts | Owner |
| 1.4 | Seek: nothing of the old position heard | Owner |
| 1.5 | Kill from recents, reopen: same song and position, paused | Operator (screenshot) |
| 1.6 | Missing file: error shown, then the next song | Operator |
| 1.7 | Focus: notification sound ducks/pauses; another music app pauses Sonus QA; unplug/BT disconnect pauses | Owner |
| 1.8 | No transitions started with every setting off | Auto `no_transitions_with_settings_off` |
| 1.9 | No ending records with every setting off (R-12) | Auto `no_endings_with_settings_off` |
| 1.10 | One session at a time; credited ≤ wall clock; one qualified play per song played past its threshold; none without enough credited time; none duplicated | Auto `one_session_at_a_time`, `credited_within_wall_clock`, `no_phantom_qualified_play`, `no_duplicate_qualified_play`, `no_missing_qualified_play` (review) |
| 1.11 | No `AndroidRuntime` crash lines for the QA pid | Operator (`logcat-transitions.txt`) |

Plan discrepancy found while preparing: Sonus imports **only `.mp3`**
(`file_picker_import_source_picker.dart:17`, `file_system_import_candidate_discovery.dart:13`,
`saf_import_candidate_discovery.dart:30`). The plan's "at least one FLAC and one M4A" (Block 1) and
"a FLAC file plays in full" (Block 4.4) cannot be imported as the plan describes. Record them as
**not applicable (MP3-only import)** unless the owner knows another path; the picker showing only MP3
files is itself worth one screenshot.

Pass: 1.1–1.11 all pass. A failure in 1.1–1.5 or 1.8–1.10 is a native-engine no-go; the later
blocks are then run only for information.

### Block 2 — Crossfade 6 s (≈20 min)

| # | Criterion | Judged by |
|---|---|---|
| 2.1 | Three ordinary transitions rated smooth/acceptable (none "bad"); no click, level jump or early cut | Owner (`owner-ratings.csv`) |
| 2.2 | Crossfade never drops music: `droppedMs = 0` | Auto `drop_ceiling` (origin crossfade) |
| 2.3 | Continuous album stays gapless: no `start` line between its tracks | Operator (report table: no transition at that time) |
| 2.4 | Song < 30 s: never overlapped (R-13); overlap ≤ ⅓ of either song | Auto `r13_overlap` |
| 2.5 | Heard crossover within 250 ms of planned (> 1 s fails; between = review) | Auto `crossover_timing` (provisional thresholds) |
| 2.6 | Next before C, Next after C, Previous before C, seek during overlap, pause/resume in overlap: no stuck audio, no double playback; cancellations logged with a reason | Owner + Auto (cancel table, `engine_cancellations` review for late/notReady/rejected) |
| 2.7 | Lock screen/notification title changes exactly once per transition | Owner/Operator (screenshots) — no automated evidence (gap G7) |
| 2.8 | Handoffs `completed` + `crossfadeHandoff`, crossover time set; ending record agrees with the log | Auto `db_consistency`, `ending_kind_vs_end_reason` |
| 2.9 | Next before C is a skip (`userSkip` + `skipped`) | Auto `ending_kind_vs_end_reason` |
| 2.10 | Qualified plays only from credited time; handoff alone never qualifies | Auto `no_phantom_qualified_play`, `ending_credit_matches_session` |
| 2.11 | Every transition's origin is crossfade | Auto `origin_matches_settings` |

### Block 3 — Fusion, Subtle/Balanced/Bold (≈40 min) — main quality judgement

Run as three blocks (one per style). The same 5 pairs each time, chosen to cover: hard ending,
long fade-out, quiet → loud, trailing silence, live/continuous pair (checklist in §4).

| # | Criterion | Judged by |
|---|---|---|
| 3.1 | Each transition rated natural/acceptable; anything cut that should not have been, clicks, pumping or level jumps noted | Owner |
| 3.2 | Subtle drops no music: `droppedMs = 0`; skipping trusted trailing silence (`trimTrailMs`) is allowed (decision §8.1) | Auto `subtle_no_music_dropped`, `drop_ceiling` |
| 3.3 | Balanced: `droppedMs ≤ min(5 s, 2 % of the outgoing recording)` | Auto `drop_ceiling` (duration from the outgoing session's `track_duration_ms`) |
| 3.4 | Bold: `droppedMs ≤ min(10 s, 5 %)` | Auto `drop_ceiling` |
| 3.5 | R-13 overlap limits | Auto `r13_overlap` |
| 3.6 | Crossover timing as 2.5 | Auto `crossover_timing` |
| 3.7 | Continuous/live pair: gapless, no overlap | Operator (no `start` line) + Owner |
| 3.8 | Mid-transition commands as 2.6 | Owner + Auto |
| 3.9 | Bluetooth/car (if available): one title change; disconnect during a transition pauses everything | Owner |
| 3.10 | Accounting as 2.8–2.10 with `fusionHandoff` | Auto |
| 3.11 | The three styles are audibly distinct (Subtle gentlest) | Owner |

### Block 4 — Skip silence (≈15 min)

| # | Criterion | Judged by |
|---|---|---|
| 4.1 | Long trailing silence: playback ends after the last sound, no click | Owner + Operator (`nextWindow=…/trimmed` in plan lines; `trimmed_trailing_ms` in ending rows) |
| 4.2 | Leading silence: starts at the first sound, no click | Owner + Operator (`trimmed_leading_ms`) |
| 4.3 | Continuous-album track and song < 30 s unchanged (window reason `protected`) | Operator |
| 4.4 | FLAC plays in full | **N/A** (MP3-only import, see Block 1) |
| 4.5 | Fixture analysis agrees with the manifest (if fixtures were converted and imported) | Auto `fixture:<id>` with `--fixtures-manifest` |
| 4.6 | Accounting checks | Auto |

### Block 5 — Loudness levelling and EQ (≈10 min)

| # | Criterion | Judged by |
|---|---|---|
| 5.1 | Loud then quiet song, per song and per album: no audible step at a gapless boundary | Owner |
| 5.2 | Each EQ preset on a loud song: no distortion or pumping | Owner |
| 5.3 | Accounting checks unaffected | Auto |

### Block 6 — Endurance, Fusion Balanced, 30 min shuffled, screen off (≈30 min unattended)

| # | Criterion | Judged by |
|---|---|---|
| 6.1 | No dropouts heard | Owner (spot listening) — underrun counters are not logged by the frozen build (gap G6) |
| 6.2 | Battery drop and thermal status recorded start/end; thermal stays < 3 | Script (`device-state-start/end`) |
| 6.3 | Sonus QA memory (TOTAL PSS) recorded start/mid/end; no steady climb > 50 % | Operator (`device-state-*.json`) |
| 6.4 | Every Fusion check from Block 3 over all transitions of the run | Auto |
| 6.5 | No crash lines | Operator |

### Block 7 — AutoLyrics (≈30 min, lower priority)

| # | Criterion | Judged by |
|---|---|---|
| 7.1 | Off by default; existing-library option off by default | Operator (screenshots) |
| 7.2 | Consent dialog wording as approved (incl. Hugging Face network-address disclosure); Wi-Fi only; progress; Cancel works | Operator (screenshots) + Owner |
| 7.3 | Full download (~190 MB) verified (size and SHA-256 by the app) | Operator (app state screenshot) |
| 7.4 | Generate now: starts, shows progress, can be cancelled, five-minute limit; during playback waits with the reason shown and the queued state is cancellable | Operator (screenshots) + Owner |
| 7.5 | `auto_lyrics_status` rows: states/methods/tiers consistent with what the screen shows; no row processed for existing-library songs without the opt-in | Operator (`db-extract.json` → `auto_lyrics_status`) |
| 7.6 | Labels on the Lyrics page; generated vs edited distinction; Remove/Regenerate confirmations name their action | Operator (screenshots) |
| 7.7 | Remove model, download again | Operator |
| 7.8 | Accuracy recorded, **not accepted** (O4 stands) | Owner |

### Block 8 — Close-out (≈10 min)

| # | Criterion | Judged by |
|---|---|---|
| 8.1 | Production identity identical to the Block 0 `before` snapshot | Script (`Compare`) |
| 8.2 | Sonus QA kept or rolled back as the owner prefers (rollback APK in `00-preflight/rollback`) | Owner |
| 8.3 | Evidence complete: every block has `block.json`, logcat files, `db/`, `analysis-*/`, `adb-commands.log` | Operator |

---

## 3. Automated vs manual, in short

Automated (analyser or scripts): production-unchanged checks, APK identity, in-place install,
device state, drop ceilings per style, Subtle music preservation, crossfade no-drop, R-13 overlap,
crossover timing, cancellation reasons, ending-record vs log consistency, D3 accounting (one session
at a time, credited ≤ wall clock, ending credit = session credit, handoff = completed, user skip =
skipped, no phantom/duplicate qualified plays, missing play flagged), no transitions/endings with
settings off, origin vs settings, fixture analysis vs manifest.

Owner judgment: everything audible (smoothness, clicks, cuts, level steps, distinct styles, dropouts),
focus behaviour with other apps and headphones/Bluetooth, lyrics quality.

Operator (me, from evidence): screens and wording, media-session title changes, protected/continuous
cases (absence of a transition), memory trend, AutoLyrics state rows.

---

## 4. Test audio

- Generated fixtures (WAV, deterministic): `C:\Projects\Sonus\qa_fixtures\1.7\2026-12-16-fixtures-v1\`
  with `fixtures_manifest.json` (SHA-256 per file and the expected analysis). They cover: click tracks
  at 120 and 128 BPM, 2.000 s leading / 8.000 s trailing silence, a continuous album pair cut at a beat
  with no silence, a 12 s fade-out ending, a hard ending, a 4 s internal pause, a near-silent track,
  a loud/quiet pair, a 20 s short song.
- **Sonus imports only MP3, and only MP3 gets a verified, cached analysis** (needed for any trim). No
  MP3 encoder is installed on this computer, so the fixtures cannot be used as generated. Options:
  (a) the owner converts them on another machine (CBR ≥ 192 kbps with a LAME/Xing gapless header, tags
  from the manifest) and records the MP3 SHA-256s; or (b) Blocks 3–4 use the owner's own MP3 library
  songs, selected with the checklist below. Option (b) is the default.

Pair-selection checklist for Block 3 (owner's MP3s; each song ≥ 90 s unless stated):
1. **Hard ending** → any song: the outgoing song ends abruptly at full level.
2. **Long fade-out** (≥ 8 s audible fade) → any song.
3. **Quiet → loud**: a quiet acoustic song followed by a loud master.
4. **Trailing silence**: a song with ≥ 5 s of silence after the music (hidden-track style or long tail).
5. **Continuous/live pair**: two consecutive tracks of a continuous or live album, played in album order.
Also have ready: one song shorter than 30 s, and one album played in order for Block 1.1. Each song
should be played once before the block (so its analysis is cached) — the analyser reports
`unchecked`, not pass, when a song had no analysis and therefore no plan.

---

## 5. Logging gaps in the frozen build (each needs a new build; not implemented)

| ID | Gap | Effect on this session |
|---|---|---|
| G1 | `SONUS_TRANSITION_PLAN` has no song identity (song id, queue entry) and no outgoing/incoming durations | Durations come from the database (outgoing session's `track_duration_ms`), matched by crossover time within 3 s; an unmatched transition's ceiling is `unchecked` |
| G2 | Fusion personality and crossfade duration are not logged | The operator declares them per block (`-Personality`); changing the style mid-block makes the analysis wrong |
| G3 | Plans rejected by `_playable`/`TransitionPlanGuard`, planner exceptions and non-overlapping plans (`gapless`/`cut`) are not logged (the plan becomes null silently) | "Why was there no transition?" cannot be answered from logs; continuous-album protection is checked only by the absence of a `start` line |
| G4 | `outgoingFadeStart`, `outgoingExit`, `incomingEntry` and the outgoing window are not logged | Planned C is checked only on the incoming side (`heardMs` vs window start + C offset) |
| G5 | `crossover heardMs` is read on the main thread after the switch, without output latency | Timing error includes scheduling jitter; thresholds are provisional |
| G6 | Mixer/output underrun counters exist (`MixerBus`, `MixOutput.underrunCount`) but are only reported by the debug PoC engine, not by `SonusMixPlayer` | Dropouts (Block 6) rely on listening |
| G7 | No log of media-session metadata changes | "Title changes exactly once" relies on screenshots/owner |
| G8 | No log line stating which engine is active at startup | Confirmed indirectly by the presence of `SonusTransition` lines and the Sound settings screen |
| G9 | AutoLyrics uses `developer.log` (not in logcat in profile builds) and logs only error types; no queue-state log (waiting reason, cooldown, thermal/battery deferral, timeout) | AutoLyrics behaviour is judged from screens and `auto_lyrics_status` rows only |
| G10 | Skip-silence windows of the outgoing song are not logged (only `nextWindow` for the incoming one) | Trailing trims are read from ending rows (`trimmed_trailing_ms`), which exist only when a setting is on |

None of these blocks the first session. They are candidates for the build after the device baseline.

---

## 6. Offline verification of the tools (2026-12-16)

- Python: `python -I -m unittest discover -s tool/device_qa_1_7/tests` (stdlib only).
- PowerShell: `powershell -NoProfile -ExecutionPolicy Bypass -File tool/device_qa_1_7/tests/Test-DeviceQaScripts.ps1`
  (fake adb and dry runs only; never a device).
- Logs: `C:\Projects\Sonus\test_runs\2026-12-16-pkg9-qa-readiness\`.

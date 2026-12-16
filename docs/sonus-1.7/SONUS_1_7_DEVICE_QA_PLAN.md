# Sonus 1.7 — Consolidated device QA session: plan for owner approval

Prepared 2026-12-15. **Nothing in this plan has been run.** The session starts only after the owner
explicitly confirms that the phone is available (decision §8.5). Production Sonus
(`com.sonus.sonus_next`) is never installed, updated, launched, force-stopped, reconfigured or
read beyond its package identity.

A computer-tested build is not a production-ready release. Passing this session does not ship
anything: every result is recorded, and release gates stay in place.

## 1. Build under test

| Item | Value |
|---|---|
| Package | `com.sonus.sonus_next.qa` ("Sonus QA"), a separate app beside production |
| Built by | `tool/build-qa.ps1` (profile mode, refuses any account settings, so it cannot sign in, sync or back up to the cloud) |
| Engine | Native engine: `--dart-define=SONUS_PLAYBACK_ENGINE=nativeMix` (QA build only; production default stays `just_audio`) |
| Source | Branch `app-update-1.7-audio-lab`, commit and APK SHA-256 filled in §9 when built |
| versionCode | From the shared build ledger, higher than the QA package now on the phone (last known 499622) |
| Signer | Same debug signer as earlier QA builds (`92dd91c7…`), checked before install; a mismatch stops the session (no uninstall without the owner's OK) |

Install is `adb install -r` of the QA APK only. The QA package keeps its own data; it currently
holds the F0 decode-harness build and test fixtures.

## 2. Safeguards and rollback

- **Production untouched:** before the first step, after the install, and at the end, record
  production's versionCode, versionName, first-install and last-update times and signature (read
  with `dumpsys package`). They must be identical every time; any difference stops the session.
- **Rollback of the QA app:** before installing, the QA APK currently on the phone is copied to the
  computer (`pm path` + `adb pull`, read-only) and kept with the session evidence, together with
  the earlier QA APKs already archived. To roll back, it is reinstalled. Uninstalling the QA app
  needs the owner's OK.
- **No cloud:** the QA build has no account settings (the build script refuses them).
- **Files:** music is only read. Test songs are imported into Sonus QA through its own picker;
  nothing is renamed, moved, tagged or deleted. Silence handling and Fusion never modify files.
- **Listening history:** the QA app has its own database; production charts and history are not
  involved.
- **Phone settings:** no system, display, rotation, volume-limit or developer settings change.
  Sonus QA is launched with `am start`, never `monkey`.
- **Other apps:** never force-stopped or interrupted by me. A phone call or another app in the
  foreground is handled per the standing QA interrupt rules.
- **Credentials:** no app data archives are unpacked; no preferences, tokens or sessions are opened.
  The QA database is read with `run-as` only for listening rows and analysis rows.
- **Stop conditions:** production identity changes; signer mismatch; a crash loop; audio that could
  be harmful (unexpected loud output); thermal status severe; the owner says stop.

## 3. What I do (expected interactions)

From the computer over ADB, on the QA package only:
- read-only checks (`adb devices`, `dumpsys package`, battery, thermal status, free storage);
- install the QA APK; launch it with `am start`;
- navigate Sonus QA with taps and key events, and take screenshots of Sonus QA screens;
- read logcat filtered to Sonus QA;
- read the QA database with `run-as` (listening sessions, ending records, qualified plays,
  analysis cache, AutoLyrics status);
- set Sonus QA's own settings (Crossfade, Fusion, Skip silence, AutoLyrics) as each test needs.

## 4. Session order (priority: native playback, then transitions, then AutoLyrics)

Each block has a go/no-go. A failing block is recorded and the session continues only where later
blocks don't depend on it.

### Block 0 — Preflight (about 10 min, no audio)
1. Production identity recorded (§2).
2. QA package identity and signer recorded; current QA APK pulled for rollback.
3. Battery level, charging state, thermal status, free storage recorded.
4. Install the QA build; production identity checked again.
5. Launch Sonus QA; confirm About shows the commit, and that the Sound settings show Crossfade,
   Fusion and Skip silence (native engine), all off.

### Block 1 — Native playback parity, everything off (about 30 min) — **go/no-go for the native engine**
Owner imports 2 albums (one gapless/continuous, one ordinary) and 6–8 single songs (MP3; at least
one FLAC and one M4A; at least one through Android's file picker (`content://`)).
1. Album in order: gapless advance, no click at boundaries.
2. Queue, shuffle, Repeat One, Repeat All, Next, Previous, queue edits while playing; notification
   and lock screen match the app.
3. Pause and resume; screen off and app in the background for 10 minutes.
4. Seek: nothing of the old position is heard.
5. Kill Sonus QA from recents, reopen: same song and position, paused.
6. A missing file: error, then the next song.
7. Focus: a notification sound; another music app starting (owner); unplugging headphones or
   disconnecting Bluetooth (owner).
8. Listening rows: one qualified play per song played past 30 s; no ending records (settings off).

### Block 2 — Crossfade (about 20 min)
Crossfade on, 6 s.
1. Three ordinary transitions: owner rates each (smooth / acceptable / bad) and notes any click,
   level jump or early cut.
2. The continuous album: still gapless (no crossfade between its tracks).
3. A song shorter than 30 s: no overlap.
4. Next before the crossover, Next after it, Previous before it, seek during the overlap, pause
   during the overlap then resume.
5. Lock screen and notification: the title changes exactly once per transition.
6. Listening rows: handoff sessions `completed` with `crossfadeHandoff`; Next-before-crossover is a
   skip; qualified plays only from credited time.

### Block 3 — Fusion (about 40 min) — **the main quality judgement**
Fusion on. For each style (Subtle, Balanced, Bold) the same 5 pairs, chosen by the owner to cover:
a hard ending, a long fade-out, a quiet song into a loud one, a song with trailing silence, and a
live or continuous-album pair.
1. Owner rates each transition (natural / acceptable / unwanted) and notes anything cut that
   should not have been, or audible clicks, pumping or level jumps.
2. I read each plan from logcat (`SONUS_TRANSITION_PLAN`: kind, overlap, crossover, dropped content;
   `SonusTransition`: start lead, pre-roll, crossover heard position, cancellations) and confirm dropped
   content never exceeds Balanced min(5 s, 2 %) or Bold min(10 s, 5 %); Subtle drops no music.
3. Mid-transition commands as in Block 2, item 4.
4. Bluetooth headphones or car (owner, if available): a transition while connected; the car or
   headset shows one title change; a disconnect during a transition pauses everything.
5. Listening rows as in Block 2, with `fusionHandoff`.

### Block 4 — Skip silence (about 15 min)
Skip silence on, Fusion and Crossfade off.
1. A song with long trailing silence: playback ends after the last sound, no click.
2. A song with leading silence: starts at the first sound, no click.
3. A continuous-album track and a song under 30 s: unchanged.
4. A FLAC file (Samsung tail loss known): plays in full (not trimmed).

### Block 5 — Loudness levelling and EQ (about 10 min)
1. A loud then a quiet song, per song and per album: no audible step at a gapless boundary.
2. Each EQ preset on a loud song: no distortion or pumping.

### Block 6 — Endurance (about 30 min, can run unattended with screen off)
1. Fusion Balanced on a 30-minute shuffled queue, screen off: no dropouts; battery and thermal
   recorded at start and end; memory of Sonus QA recorded.

### Block 7 — AutoLyrics (about 30 min, lower priority)
1. AutoLyrics settings: off by default; the existing-library option off by default.
2. Download the model: the consent dialog, Wi-Fi only, progress, Cancel, then a full download
   (about 190 MB from Hugging Face; the owner confirms the network). Size and checksum verified.
3. Generate now on one song with existing unsynced lyrics (alignment) and one with none
   (transcription), not charging: it starts, shows progress, can be cancelled, and respects the
   time limit. During playback it is refused or deferred with the explanation.
4. Labels on the Lyrics page; the explanation sheet; edit generated lyrics (they become the
   owner's).
5. Remove the model; download again.
6. Optional (overnight, owner's choice): charging and idle with the existing-library option on;
   next morning, how many songs were processed and whether Android allowed it in the background.

### Block 8 — Close-out (about 10 min)
1. Production identity checked a final time.
2. Sonus QA left installed (or rolled back, if the owner prefers).
3. Evidence saved to `C:\Projects\Sonus\test_runs\<date>-sonus-1-7-device-qa\` (logs, screenshots,
   database extracts without personal data beyond song titles the owner chose).

## 5. Tests that need the owner

| Block | What the owner does |
|---|---|
| 1 | Chooses and imports the test songs and albums in Sonus QA (Android picker); starts another music app; unplugs headphones or disconnects Bluetooth |
| 2–4 | Listens and rates each transition; reports clicks, cuts or level jumps |
| 3 | Picks the 5 pairs; connects Bluetooth headphones or the car if available |
| 7 | Confirms the network for the 190 MB download; judges the generated lyrics |
| 6, 7.6 | Leaves the phone charging and idle (optional, overnight) |

Everything else I run and record.

## 6. Pass criteria (from the plan and the decisions)

- Native engine (Block 1): every item behaves as with `just_audio`; listening rows match.
- Transitions: no clicks or audible artefacts; no musical content dropped beyond the ceilings; one
  title change per transition; mid-transition commands follow D3 §7.1; listening rows match the
  D3 test matrix.
- Skip silence: no cut-off endings; protected categories unchanged.
- AutoLyrics: Generate now behaves per §8.2; nothing transcribes the existing library without the
  opt-in; model integrity enforced. Accuracy is recorded, not accepted (O4).

Results go into the implementation plan §18.4 backlog with pass, fail or not run per item.
Switching the default engine to native, or calling any feature production-ready, remains a
separate owner decision after this session.

## 7. Not covered in this session

Android Auto browsing in a real car head unit (unless available), TalkBack review, multi-day
background AutoLyrics reliability, and a full F1-2 analysis re-run (covered indirectly by Blocks
2–4).

## 8. Time

About 3 h 15 min attended, plus the optional unattended blocks. It can be split at any block
boundary.

## 9. Build identity

Current QA build (supersedes vc 502354 / `cda0d45a…`, built from `a1ec961a` before the round-3
wording corrections; that APK is archived but must not be used for the session).

| Item | Value |
|---|---|
| Commit | `7bd5c9e6` (`7bd5c9e60d5a872fc80a42592a8d051e6f5a3c55`), pushed; batched regression 12,880 passed / 0 failed |
| Command | `tool/build-qa.ps1 --dart-define=SONUS_PLAYBACK_ENGINE=nativeMix` (profile, flavour `qa`) |
| Package | `com.sonus.sonus_next.qa`, label "Sonus QA", artwork provider `com.sonus.sonus_next.qa.artwork`, no account settings (checked by the script) |
| versionCode / versionName | 503471 / 1.6.0 (versionName is not bumped for 1.7 yet) |
| APK | `C:\Projects\Sonus\apk_builds\2026-12-16-qa-7bd5c9e6\app-qa-profile.apk`, 141,562,563 bytes |
| SHA-256 | `7438b65f91efd924a1b7588c3e5e5a971132f7b977add6125b19837e9b020bc7` |
| Signer | Android Debug, SHA-256 `92dd91c7be6e2de9d3f98b62fb61802fc2eb12ce548116a632b119a3a30776ab` (same as earlier QA builds) |
| Native libraries | `libsonus_asr.so` for arm64-v8a and x86_64 |
| Build log | `C:\Projects\Sonus\test_runs\2026-12-15-wording-round3\06-qa-build.log` |

Any further code or wording change means a new build (new versionCode and hash) before the session.

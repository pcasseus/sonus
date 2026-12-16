# Sonus 1.7 device QA tools

Repeatable, low-manual-effort tooling for the consolidated device QA session
(`docs/sonus-1.7/SONUS_1_7_DEVICE_QA_PLAN.md`). Acceptance criteria and the one-page runbook are in
`docs/sonus-1.7/SONUS_1_7_DEVICE_QA_ACCEPTANCE.md`.

**Use on a phone only after the owner has explicitly authorised the session.** Until then run only the
offline tests and `-DryRun`.

## Safeguards built in

- Every adb command passes `Test-SonusQaAdbArguments` (`SonusDeviceQa.ps1`), an allowlist of command
  shapes. Sonus QA (`com.sonus.sonus_next.qa`) only; production (`com.sonus.sonus_next`) only for the
  read-only `dumpsys package` identity check. Refused: uninstall, `pm clear`, settings, rotation,
  `monkey`, `input`, `force-stop`, `logcat -c`, `tar`/app-data archives, preferences, any other file,
  `install -d`, and installing any APK whose SHA-256 is not the approved one.
- `-DryRun` prints the exact adb commands and sends nothing.
- `Invoke-QaPreflight.ps1 -Mode Install` is a dry run unless `-Execute` is given; it refuses an APK
  other than the frozen build (`7438b65f…bc7`, versionCode 503471), a downgrade or reinstall, and stops
  if production's identity changes or the update is not in place. The installed QA APK is pulled for
  rollback first.
- Sonus QA is launched only with `am start`. Screenshots are refused unless Sonus QA is in front.
- The database is read only as a copy (`exec-out run-as … cat databases/sonus_next.db`, two identical
  copies), opened read-only and immutable, SELECT only. The extract leaves out user, artist, album,
  file-path fields and lyric text; song titles are kept.
- Evidence goes to new, uniquely named files and folders; nothing is overwritten or deleted.
  `adb-commands.log` in each folder lists every command sent.

## Files

| File | What it does |
|---|---|
| `SonusDeviceQa.ps1` | Shared constants (frozen build identity), the adb guard, adb helpers, parsers |
| `Invoke-QaPreflight.ps1` | `-Mode Snapshot` (production + QA identity, battery, thermal, storage → JSON), `Compare` (offline diff; fails on any production change), `Install` (frozen APK only, `-Execute` to run), `RollbackPull` |
| `Invoke-QaEvidence.ps1` | `NewSession`, `StartBlock`/`StopBlock` (logcat capture filtered to `SonusTransition`, `flutter`, `AndroidRuntime` plus Sonus QA's pid; device state; database copy and extract; analysis), `Screenshot`, `DeviceState`, `ExtractDb`, `Launch` |
| `extract_qa_db.py` | Read-only extract of a database copy: sessions, ending records, qualified plays, AutoLyrics status, analysis summaries |
| `analyse_transitions.py` | Per-transition table and verdicts (Markdown + JSON) |
| `make_fixtures.py` + `fixtures_manifest.json` | Deterministic WAV fixtures and their expected analysis |
| `tests/` | Offline tests: Python unittest, PowerShell runner with `fake-adb.ps1` |

## How to run (session day)

```powershell
$t = '<repo>\tool\device_qa_1_7'; $serial = '<adb devices serial>'
$s = @(& "$t\Invoke-QaEvidence.ps1" -Action NewSession -Serial $serial)[-1]
& "$t\Invoke-QaPreflight.ps1" -Mode Snapshot -Serial $serial -SessionDir $s -Label before
& "$t\Invoke-QaPreflight.ps1" -Mode Install  -Serial $serial -SessionDir $s            # dry run
& "$t\Invoke-QaPreflight.ps1" -Mode Install  -Serial $serial -SessionDir $s -Execute   # owner OK
$b = @(& "$t\Invoke-QaEvidence.ps1" -Action StartBlock -Serial $serial -SessionDir $s -Block 3 -Label fusion-bold -Settings fusion -Personality bold)[-1]
& "$t\Invoke-QaEvidence.ps1" -Action Screenshot -Serial $serial -BlockDir $b -Name now-playing
& "$t\Invoke-QaEvidence.ps1" -Action StopBlock  -Serial $serial -BlockDir $b           # extract + analysis
```

The session folder is `C:\Projects\Sonus\test_runs\<date>-sonus-1-7-device-qa[-n]\` with
`00-preflight\` (identity snapshots, compare reports, rollback APK) and `blocks\<NN>-<label>-<stamp>\`
(`block.json`, `logcat-*.txt`, `screenshots\`, `device-state-*.json`, `db\`, `owner-ratings.csv`,
`analysis-<stamp>\report.md|json`).

Re-run an analysis at any time (it writes a new `analysis-*` folder):

```powershell
python -I "$t\analyse_transitions.py" --block-dir $b [--fixtures-manifest "$t\fixtures_manifest.json"]
```

Verdicts: `pass`, `fail`, `review` (needs a look), `incomplete` (a check lacked data: never a pass).

## Fixtures

```powershell
python -I "$t\make_fixtures.py" --out C:\Projects\Sonus\qa_fixtures\1.7\<new-dated-dir>
python -I "$t\make_fixtures.py" --verify C:\Projects\Sonus\qa_fixtures\1.7\2026-12-16-fixtures-v1
```

Audio is written outside git; only the generator and `fixtures_manifest.json` are versioned. Sonus
imports only `.mp3` and trims only on verified (MP3) analysis, so the WAVs must be converted to MP3
(with the manifest's tags) on a machine that has an encoder before they can be used on the phone.
Otherwise the owner's own MP3s are used (pair checklist in the acceptance document §4).

## Offline tests

```powershell
python -I -m unittest discover -s tool\device_qa_1_7\tests
powershell -NoProfile -ExecutionPolicy Bypass -File tool\device_qa_1_7\tests\Test-DeviceQaScripts.ps1
```

Requirements: Python 3.10+ (standard library only), Windows PowerShell 5.1. The PowerShell tests use
`tests\fake-adb.ps1` and never a real adb.

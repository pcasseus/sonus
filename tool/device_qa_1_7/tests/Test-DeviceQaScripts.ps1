param([string] $Python = 'python')

# Offline tests of the Sonus 1.7 device QA PowerShell scripts. Uses ONLY
# tests\fake-adb.ps1 (never a real adb) and -DryRun. Exit code 0 when
# every test passes.

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'SonusDeviceQa.ps1')
$fake = Join-Path $PSScriptRoot 'fake-adb.ps1'
$preflight = Join-Path $root 'Invoke-QaPreflight.ps1'
$evidence = Join-Path $root 'Invoke-QaEvidence.ps1'

$script:passed = 0
$script:failed = @()
function Test-Case([string] $Name, [scriptblock] $Body) {
    try { & $Body; $script:passed++; Write-Host "PASS $Name" }
    catch { $script:failed += "$Name : $($_.Exception.Message)"; Write-Host "FAIL $Name : $($_.Exception.Message)" }
}
function Assert-True($Condition, [string] $Message) { if (-not $Condition) { throw "assertion failed: $Message" } }
function Assert-Throws([scriptblock] $Body, [string] $Pattern) {
    try { & $Body } catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw "threw '$($_.Exception.Message)', expected /$Pattern/" }
        return
    }
    throw "did not throw (expected /$Pattern/)"
}

$work = Join-Path ([IO.Path]::GetTempPath()) ("sonus-qa-ps-tests-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null

function New-FakeState {
    $state = Join-Path $work ("state-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $state | Out-Null
    $prod = @'
Packages:
  Package [com.sonus.sonus_next] (1a2b3c):
    userId=10234
    codePath=/data/app/~~AAA==/com.sonus.sonus_next-BBB==
    versionCode=480000 minSdk=24 targetSdk=35
    versionName=1.6.0
    pkgFlags=[ HAS_CODE ALLOW_CLEAR_USER_DATA ALLOW_BACKUP ]
    timeStamp=2026-11-01 10:00:00
    firstInstallTime=2026-01-05 12:00:00
    lastUpdateTime=2026-11-01 10:00:00
    signatures=PackageSignatures{9f8e7d6 version:3, signatures:[aabbccdd], past signatures:[]}
    User 0: ceDataInode=1 installed=true
'@
    $qa = $prod -replace 'com\.sonus\.sonus_next', 'com.sonus.sonus_next.qa' -replace 'versionCode=480000', 'versionCode=499622' -replace 'firstInstallTime=[^\r\n]+', 'firstInstallTime=2026-12-01 09:00:00' -replace 'PackageSignatures\{9f8e7d6', 'PackageSignatures{1111111'
    [IO.File]::WriteAllText((Join-Path $state 'prod-dump.txt'), $prod)
    [IO.File]::WriteAllText((Join-Path $state 'qa-dump.txt'), $qa)
    [IO.File]::WriteAllText((Join-Path $state 'epoch.txt'), "$([DateTimeOffset]::Parse('2026-12-20T09:59:00Z').ToUnixTimeSeconds())")
    [IO.File]::WriteAllText((Join-Path $state 'foreground.txt'), "  topResumedActivity=ActivityRecord{abc u0 com.sonus.sonus_next.qa/com.sonus.sonus_next.MainActivity t12}")
    Copy-Item (Join-Path $PSScriptRoot 'fixtures\fusion_balanced_logcat.txt') (Join-Path $state 'logcat.txt')
    $db = Join-Path $state 'qa.db'
    $code = "import sys, pathlib; sys.path.insert(0, r'$PSScriptRoot'); import test_extract_and_fixtures as t; t.make_db(pathlib.Path(r'$db'))"
    & $Python -I -c $code
    if ($LASTEXITCODE -ne 0) { throw 'could not build the fake database' }
    $env:FAKE_ADB_STATE = $state
    $env:FAKE_ADB_LOG = Join-Path $state 'calls.log'
    return $state
}
function Get-Calls([string] $State) {
    $path = Join-Path $State 'calls.log'
    if (Test-Path $path) { return @(Get-Content $path) }
    return @()
}
function New-Session {
    $folder = & $evidence -Action NewSession -SessionRoot (Join-Path $work 'runs') -Serial FAKE123
    return @($folder)[-1]
}

# ------------------------------------------------------------------ guard

Test-Case 'guard allows the documented read-only and QA-only shapes' {
    $allowed = @(
        @('devices'),
        @('shell', 'dumpsys', 'package', 'com.sonus.sonus_next'),
        @('shell', 'dumpsys', 'package', 'com.sonus.sonus_next.qa'),
        @('shell', 'getprop', 'ro.product.model'),
        @('shell', 'dumpsys', 'battery'),
        @('shell', 'dumpsys', 'thermalservice'),
        @('shell', 'df', '/data'),
        @('shell', 'date', '+%s'),
        @('shell', 'pidof', 'com.sonus.sonus_next.qa'),
        @('shell', 'dumpsys', 'meminfo', 'com.sonus.sonus_next.qa'),
        @('shell', 'dumpsys', 'activity', 'activities'),
        @('shell', 'pm', 'path', 'com.sonus.sonus_next.qa'),
        @('shell', 'am', 'start', '-W', '-n', 'com.sonus.sonus_next.qa/com.sonus.sonus_next.MainActivity'),
        @('shell', 'run-as', 'com.sonus.sonus_next.qa', 'ls', '-l', 'databases'),
        @('exec-out', 'run-as', 'com.sonus.sonus_next.qa', 'cat', 'databases/sonus_next.db'),
        @('exec-out', 'screencap', '-p'),
        @('pull', '/data/app/~~abc==/com.sonus.sonus_next.qa-xyz==/base.apk', 'C:\x\a.apk'),
        @('logcat', '-v', 'threadtime', '-v', 'year', '-v', 'UTC', '-T', '1797760740.000', '-s', 'SonusTransition:V', 'flutter:V', 'AndroidRuntime:E'),
        @('logcat', '-d', '--pid=4321', '*:S')
    )
    foreach ($a in $allowed) {
        $r = Test-SonusQaAdbArguments $a
        Assert-True ($null -eq $r) "expected allowed: $($a -join ' ') ($r)"
    }
}

Test-Case 'guard refuses production, destructive and unlisted commands' {
    $refused = @(
        @('uninstall', 'com.sonus.sonus_next.qa'),
        @('uninstall', 'com.sonus.sonus_next'),
        @('shell', 'pm', 'clear', 'com.sonus.sonus_next.qa'),
        @('shell', 'pm', 'uninstall', 'com.sonus.sonus_next.qa'),
        @('shell', 'pm', 'path', 'com.sonus.sonus_next'),
        @('shell', 'am', 'start', '-n', 'com.sonus.sonus_next/com.sonus.sonus_next.MainActivity'),
        @('shell', 'am', 'force-stop', 'com.sonus.sonus_next.qa'),
        @('shell', 'am', 'force-stop', 'com.sonus.sonus_next'),
        @('shell', 'monkey', '-p', 'com.sonus.sonus_next.qa', '1'),
        @('shell', 'settings', 'put', 'system', 'user_rotation', '1'),
        @('shell', 'input', 'tap', '10', '10'),
        @('shell', 'run-as', 'com.sonus.sonus_next', 'ls', '-l', 'databases'),
        @('exec-out', 'run-as', 'com.sonus.sonus_next', 'cat', 'databases/sonus_next.db'),
        @('exec-out', 'run-as', 'com.sonus.sonus_next.qa', 'tar', '-cf', '-', '.'),
        @('exec-out', 'run-as', 'com.sonus.sonus_next.qa', 'cat', 'shared_prefs/FlutterSharedPreferences.xml'),
        @('shell', 'run-as', 'com.sonus.sonus_next.qa', 'rm', 'databases/sonus_next.db'),
        @('pull', '/data/app/~~abc==/com.sonus.sonus_next-xyz==/base.apk', 'C:\x\a.apk'),
        @('pull', '/data/data/com.sonus.sonus_next.qa/databases/sonus_next.db', 'C:\x\a.db'),
        @('install', '-r', '-d', 'x.apk'),
        @('install', 'x.apk'),
        @('logcat', '-c'),
        @('logcat', '-G', '16M'),
        @('logcat', '-f', '/sdcard/x'),
        @('shell', 'dumpsys', 'package', 'com.other.app'),
        @('shell', 'dumpsys', 'package', 'com.sonus.sonus_next', 'extra'),
        @('shell', 'dumpsys', 'package', 'COM.SONUS.SONUS_NEXT'),
        @('SHELL', 'dumpsys', 'battery'),
        @('shell', 'reboot'),
        @('reboot'),
        @()
    )
    foreach ($a in $refused) {
        $r = Test-SonusQaAdbArguments $a
        Assert-True ($null -ne $r) "expected refused: $($a -join ' ')"
    }
}

Test-Case 'guard refuses installing an APK that is not approved' {
    $apk = Join-Path $work 'other.apk'
    [IO.File]::WriteAllBytes($apk, [byte[]](9, 9, 9))
    $r = Test-SonusQaAdbArguments @('install', '-r', $apk)
    Assert-True ($r -match 'not an approved build') "got: $r"
}

Test-Case 'Invoke-SonusQaAdb never runs a refused command, even in a dry run' {
    $state = New-FakeState
    Assert-Throws { Invoke-SonusQaAdb -Adb $fake -Serial FAKE123 -Arguments @('shell', 'pm', 'clear', 'com.sonus.sonus_next.qa') } 'guard'
    Assert-Throws { Invoke-SonusQaAdb -Adb $fake -Serial FAKE123 -Arguments @('uninstall', 'com.sonus.sonus_next') -DryRun } 'guard'
    Assert-True ((Get-Calls $state).Count -eq 0) 'the fake adb was called'
}

Test-Case 'package dump parsing ignores the PackageSignatures object id' {
    $state = New-FakeState
    $a = ConvertFrom-SonusPackageDump -Dump (Get-Content (Join-Path $state 'prod-dump.txt') -Raw) -Package 'com.sonus.sonus_next'
    Assert-True ($a.installed -and $a.versionCode -eq 480000) 'versionCode'
    Assert-True ($a.firstInstallTime -eq '2026-01-05 12:00:00') 'firstInstallTime'
    Assert-True ($a.signatureDigests -eq 'aabbccdd' -and $a.signatureScheme -eq '3') "signature: $($a.signatureDigests)"
    $missing = ConvertFrom-SonusPackageDump -Dump 'Unable to find package: x' -Package 'com.sonus.sonus_next'
    Assert-True (-not $missing.installed) 'not installed'
    # The production section must not be confused with the QA one.
    $qa = ConvertFrom-SonusPackageDump -Dump (Get-Content (Join-Path $state 'qa-dump.txt') -Raw) -Package 'com.sonus.sonus_next'
    Assert-True (-not $qa.installed) 'QA dump read as production'
}

# ------------------------------------------------------------------ preflight

Test-Case 'preflight snapshot dry run prints commands and touches nothing' {
    $state = New-FakeState
    $session = New-Session
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $preflight -Mode Snapshot -Serial FAKE123 -SessionDir $session -Label before -DryRun -Adb $fake 6>&1 | Out-String
    Assert-True ($LASTEXITCODE -eq 0) "exit $LASTEXITCODE : $out"
    Assert-True ($out -match 'DRYRUN adb -s FAKE123 shell dumpsys package com\.sonus\.sonus_next\b') 'prod dumpsys printed'
    Assert-True ($out -match 'DRYRUN adb devices') 'devices printed'
    Assert-True ((Get-Calls $state).Count -eq 0) 'fake adb called in a dry run'
    Assert-True (@(Get-ChildItem (Join-Path $session '00-preflight')).Count -eq 0) 'files written in a dry run'
}

Test-Case 'preflight snapshot and compare (unchanged, then a production change)' {
    $state = New-FakeState
    $session = New-Session
    & $preflight -Mode Snapshot -Serial FAKE123 -SessionDir $session -Label before -Adb $fake | Out-Null
    Start-Sleep -Milliseconds 1100
    & $preflight -Mode Snapshot -Serial FAKE123 -SessionDir $session -Label same -Adb $fake | Out-Null
    $files = @(Get-ChildItem (Join-Path $session '00-preflight') -Filter 'identity-*.json' | Sort-Object Name)
    Assert-True ($files.Count -eq 2) "snapshots: $($files.Count)"
    $snap = Read-SonusJson $files[0].FullName
    Assert-True ($snap.production.versionCode -eq 480000 -and $snap.qa.versionCode -eq 499622) 'parsed versions'
    Assert-True ($snap.battery.level -eq '81' -and $snap.thermal_status -eq 0) 'device state'
    Assert-True (Test-Path (Join-Path $session '00-preflight\adb-commands.log')) 'command log'
    $before = ($files | Where-Object Name -like 'identity-before-*').FullName
    $same = ($files | Where-Object Name -like 'identity-same-*').FullName
    & $preflight -Mode Compare -Before $before -After $same | Out-Null
    $prod = (Get-Content (Join-Path $state 'prod-dump.txt') -Raw) -replace 'lastUpdateTime=[^\r\n]+', 'lastUpdateTime=2026-12-20 11:00:00'
    [IO.File]::WriteAllText((Join-Path $state 'prod-dump.txt'), $prod)
    Start-Sleep -Milliseconds 1100
    & $preflight -Mode Snapshot -Serial FAKE123 -SessionDir $session -Label changed -Adb $fake | Out-Null
    $changed = (Get-ChildItem (Join-Path $session '00-preflight') -Filter 'identity-changed-*.json').FullName
    Assert-Throws { & $preflight -Mode Compare -Before $before -After $changed } 'STOP THE SESSION.*lastUpdateTime'
    $allCalls = (Get-Calls $state) -join "`n"
    Assert-True ($allCalls -notmatch 'install|uninstall|clear|force-stop') 'unexpected device command'
}

Test-Case 'install refuses an APK that is not the approved build, before any adb' {
    $state = New-FakeState
    $session = New-Session
    $apk = Join-Path $work 'wrong.apk'
    [IO.File]::WriteAllBytes($apk, [byte[]](1, 2, 3))
    Assert-Throws { & $preflight -Mode Install -Serial FAKE123 -SessionDir $session -Apk $apk -Adb $fake -Execute } 'not the approved'
    Assert-True ((Get-Calls $state).Count -eq 0) 'adb called before the hash check'
}

Test-Case 'install without -Execute is a dry run (reads identity, installs nothing)' {
    $state = New-FakeState
    $session = New-Session
    $apk = Join-Path $work 'approved.apk'
    [IO.File]::WriteAllBytes($apk, [byte[]](7, 7, 7, 7))
    $sha = Get-SonusFileSha256 $apk
    $out = & $preflight -Mode Install -Serial FAKE123 -SessionDir $session -Apk $apk -ExpectedSha256 $sha -Adb $fake 6>&1 | Out-String
    $calls = (Get-Calls $state) -join "`n"
    Assert-True ($calls -notmatch '(^|\n)-s FAKE123 install') "install was sent: $calls"
    Assert-True ($calls -notmatch 'pull') 'pull was sent'
    Assert-True ($out -match 'DRYRUN adb -s FAKE123 install -r') 'install printed'
    Assert-True ($out -match 'Install not run') 'dry-run notice'
}

Test-Case 'install -Execute updates QA in place and checks production' {
    $state = New-FakeState
    $session = New-Session
    $apk = Join-Path $work 'approved2.apk'
    [IO.File]::WriteAllBytes($apk, [byte[]](7, 7, 7, 8))
    $sha = Get-SonusFileSha256 $apk
    $out = & $preflight -Mode Install -Serial FAKE123 -SessionDir $session -Apk $apk -ExpectedSha256 $sha -Adb $fake -Execute | Out-String
    $calls = @(Get-Calls $state)
    Assert-True (@($calls | Where-Object { $_ -match '^-s FAKE123 install -r ' }).Count -eq 1) 'one install'
    Assert-True (@($calls | Where-Object { $_ -match '^-s FAKE123 pull /data/app/.*com\.sonus\.sonus_next\.qa-' }).Count -eq 1) 'rollback pull'
    Assert-True ($out -match 'Installed Sonus QA versionCode 503471 in place') $out
    Assert-True (@(Get-ChildItem (Join-Path $session '00-preflight\rollback') -Filter '*.apk').Count -eq 1) 'rollback apk saved'
}

Test-Case 'install -Execute stops when production changes' {
    $state = New-FakeState
    [IO.File]::WriteAllText((Join-Path $state 'install-changes-prod.txt'), 'yes')
    $session = New-Session
    $apk = Join-Path $work 'approved3.apk'
    [IO.File]::WriteAllBytes($apk, [byte[]](7, 7, 7, 9))
    $sha = Get-SonusFileSha256 $apk
    Assert-Throws { & $preflight -Mode Install -Serial FAKE123 -SessionDir $session -Apk $apk -ExpectedSha256 $sha -Adb $fake -Execute } 'STOP THE SESSION'
}

Test-Case 'install refuses a downgrade or reinstall' {
    $state = New-FakeState
    $qa = (Get-Content (Join-Path $state 'qa-dump.txt') -Raw) -replace 'versionCode=499622', 'versionCode=503471'
    [IO.File]::WriteAllText((Join-Path $state 'qa-dump.txt'), $qa)
    $session = New-Session
    $apk = Join-Path $work 'approved4.apk'
    [IO.File]::WriteAllBytes($apk, [byte[]](7, 7, 7, 10))
    $sha = Get-SonusFileSha256 $apk
    Assert-Throws { & $preflight -Mode Install -Serial FAKE123 -SessionDir $session -Apk $apk -ExpectedSha256 $sha -Adb $fake -Execute } 'Downgrades and reinstalls'
    Assert-True (((Get-Calls $state) -join "`n") -notmatch 'install -r') 'install sent'
}

Test-Case 'default APK is the frozen build path and hash' {
    Assert-True ($SonusFrozenApkSha256 -eq '7438b65f91efd924a1b7588c3e5e5a971132f7b977add6125b19837e9b020bc7') 'hash'
    Assert-True ($SonusFrozenVersionCode -eq 503471) 'versionCode'
    Assert-True ($SonusFrozenApk -like '*2026-12-16-qa-7bd5c9e6\app-qa-profile.apk') 'path'
}

# ------------------------------------------------------------------ evidence

Test-Case 'evidence dry run prints commands and starts nothing' {
    $state = New-FakeState
    $session = New-Session
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $evidence -Action StartBlock -Serial FAKE123 -SessionDir $session -Block 3 -Label fusion-bold -Settings fusion -Personality bold -DryRun -Adb $fake 6>&1 | Out-String
    Assert-True ($LASTEXITCODE -eq 0) "exit $LASTEXITCODE : $out"
    Assert-True ($out -match 'DRYRUN adb -s FAKE123 logcat -v threadtime -v year -v UTC -T \d+\.000 -s SonusTransition:V flutter:V AndroidRuntime:E') $out
    Assert-True ((Get-Calls $state).Count -eq 0) 'fake adb called in a dry run'
    Assert-True (@(Get-ChildItem (Join-Path $session 'blocks')).Count -eq 0) 'block folder created in a dry run'
}

Test-Case 'evidence block: start, screenshot, stop with database extract and analysis' {
    $state = New-FakeState
    $session = New-Session
    $block = @(& $evidence -Action StartBlock -Serial FAKE123 -SessionDir $session -Block 3 -Label fusion-balanced -Settings fusion -Personality balanced -Adb $fake)[-1]
    Assert-True (Test-Path (Join-Path $block 'block.json')) "no block.json in $block"
    Assert-True (Test-Path (Join-Path $block 'owner-ratings.csv')) 'ratings template'
    $info = Read-SonusJson (Join-Path $block 'block.json')
    Assert-True ($info.settings.personality -eq 'balanced' -and $info.qa_pids[0] -eq 4321) 'block settings'
    Start-Sleep -Seconds 3   # let the fake logcat capture finish writing
    $shot = @(& $evidence -Action Screenshot -Serial FAKE123 -BlockDir $block -Name now-playing -Adb $fake)[-1]
    Assert-True ((Get-Item $shot).Length -eq 8) 'screenshot bytes'
    [IO.File]::WriteAllText((Join-Path $state 'epoch.txt'), "$([DateTimeOffset]::Parse('2026-12-20T10:15:00Z').ToUnixTimeSeconds())")
    & $evidence -Action StopBlock -Serial FAKE123 -BlockDir $block -Adb $fake -Python $Python | Out-Null
    $info = Read-SonusJson (Join-Path $block 'block.json')
    Assert-True ($info.device_window.until_utc -eq '2026-12-20T10:15:00.000000Z') "until $($info.device_window.until_utc)"
    Assert-True (Test-Path (Join-Path $block 'logcat-transitions.txt')) 'streamed capture'
    Assert-True ((Get-Content (Join-Path $block 'logcat-dump.txt') -Raw) -match 'SonusTransition') 'dump'
    $copies = @(Get-ChildItem (Join-Path $block 'db') -Filter '*.db')
    Assert-True ($copies.Count -eq 2) "db copies: $($copies.Count)"
    Assert-True ((Get-SonusFileSha256 $copies[0].FullName) -eq (Get-SonusFileSha256 (Join-Path $state 'qa.db'))) 'db copy byte-identical'
    $extract = Read-SonusJson (Join-Path $block 'db\db-extract.json')
    Assert-True (@($extract.sessions).Count -eq 2) "sessions in window: $(@($extract.sessions).Count)"
    $report = @(Get-ChildItem $block -Directory -Filter 'analysis-*')
    Assert-True ($report.Count -eq 1) 'analysis folder'
    $json = Read-SonusJson (Join-Path $report[0].FullName 'report.json')
    Assert-True ($json.inputs.personality -eq 'balanced') 'analysed as balanced'
    Assert-True ($json.counts.crossed -eq 2) "crossed $($json.counts.crossed)"
    Assert-True (Test-Path (Join-Path $block 'adb-commands.log')) 'command log'
    Assert-Throws { & $evidence -Action StopBlock -Serial FAKE123 -BlockDir $block -Adb $fake -SkipAnalysis } 'already stopped'
    $calls = (Get-Calls $state) -join "`n"
    Assert-True ($calls -notmatch 'install|uninstall| clear|force-stop|settings|monkey|input|tar ') "unexpected device command: $calls"
}

Test-Case 'start block while Sonus QA is not running records no pids' {
    $state = New-FakeState
    $session = New-Session
    [IO.File]::WriteAllText((Join-Path $state 'not-running.txt'), 'x')
    $block = @(& $evidence -Action StartBlock -Serial FAKE123 -SessionDir $session -Block 1 -Label parity -Settings off -Adb $fake)[-1]
    $info = Read-SonusJson (Join-Path $block 'block.json')
    Assert-True (@($info.qa_pids).Count -eq 0) "pids: $(@($info.qa_pids) -join ',')"
    Assert-True (-not (Test-Path (Join-Path $block 'logcat-app.txt'))) 'no per-pid capture without a pid'
    Start-Sleep -Seconds 2
}

Test-Case 'start block accepts a label up to its 40-character limit' {
    $state = New-FakeState
    $session = New-Session
    $label = 'gapless-capture-503892-with-a-long-label'
    $block = @(& $evidence -Action StartBlock -Serial FAKE123 -SessionDir $session -Block 1 -Label $label -Settings off -Adb $fake)[-1]
    Assert-True ((Split-Path $block -Leaf) -like "01-$label-*") "block folder $block"
    Start-Sleep -Seconds 2
}

Test-Case 'screenshot refused when another app is in front' {
    $state = New-FakeState
    $session = New-Session
    $block = @(& $evidence -Action StartBlock -Serial FAKE123 -SessionDir $session -Block 1 -Label parity -Settings off -Adb $fake)[-1]
    [IO.File]::WriteAllText((Join-Path $state 'foreground.txt'), "  topResumedActivity=ActivityRecord{abc u0 com.sonus.sonus_next/com.sonus.sonus_next.MainActivity t3}")
    Assert-Throws { & $evidence -Action Screenshot -Serial FAKE123 -BlockDir $block -Adb $fake } "not Sonus QA"
    Assert-True (((Get-Calls $state) -join "`n") -notmatch 'screencap') 'screencap was sent'
    Start-Sleep -Seconds 2
}

Test-Case 'launch uses am start on the QA component only' {
    $state = New-FakeState
    & $evidence -Action Launch -Serial FAKE123 -Adb $fake | Out-Null
    $calls = Get-Calls $state
    Assert-True ($calls -contains '-s FAKE123 shell am start -W -n com.sonus.sonus_next.qa/com.sonus.sonus_next.MainActivity') ($calls -join ';')
}

Write-Host ''
Write-Host "$script:passed passed, $($script:failed.Count) failed. Work folder: $work"
foreach ($f in $script:failed) { Write-Host "  FAILED: $f" }
exit $(if ($script:failed.Count) { 1 } else { 0 })

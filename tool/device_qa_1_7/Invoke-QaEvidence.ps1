param(
    # NewSession   create the session evidence folder (no device needed)
    # StartBlock   open a block folder, record device state, start logcat capture
    # StopBlock    stop the capture, record device state, copy the QA database,
    #              extract its rows and run the analyser
    # Screenshot   screenshot of Sonus QA (refused when another app is in front)
    # DeviceState  battery, thermal status, storage, Sonus QA memory
    # ExtractDb    copy the QA database (run-as) and extract the block's rows
    # Launch       start Sonus QA with am start
    [Parameter(Mandatory)] [ValidateSet('NewSession', 'StartBlock', 'StopBlock', 'Screenshot', 'DeviceState', 'ExtractDb', 'Launch')] [string] $Action,
    [string] $Serial,
    [string] $SessionDir,
    [string] $SessionRoot = 'C:\Projects\Sonus\test_runs',
    [string] $BlockDir,
    # StartBlock: the QA plan block (0..8) and a short label.
    [ValidatePattern('^[0-8]$')] [string] $Block,
    [ValidatePattern('^[a-z0-9-]{1,40}$')] [string] $Label,
    # StartBlock: Sonus QA's settings during the block, as set by the operator.
    [ValidateSet('off', 'crossfade', 'fusion', 'skipSilence')] [string] $Settings,
    [ValidateSet('subtle', 'balanced', 'bold')] [string] $Personality,
    [ValidateRange(1, 12)] [int] $CrossfadeSeconds = 0,
    [switch] $SkipSilence,
    # Screenshot: a short name for the file.
    [ValidatePattern('^[a-z0-9-]{1,40}$')] [string] $Name = 'screen',
    [switch] $SkipDb,
    [switch] $SkipAnalysis,
    [switch] $DryRun,
    [string] $Adb,
    [string] $Python = 'python'
)

# Sonus 1.7 device QA evidence collector. Only Sonus QA is touched:
# every adb command passes the guard in SonusDeviceQa.ps1. Evidence is
# written to new files and folders only and is never deleted.

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'SonusDeviceQa.ps1')
if (-not $Adb) { $Adb = Get-SonusDefaultAdb }

$analyser = Join-Path $PSScriptRoot 'analyse_transitions.py'
$extractor = Join-Path $PSScriptRoot 'extract_qa_db.py'

function Read-Adb([string[]] $Arguments) {
    (Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments $Arguments -DryRun:$DryRun) -join "`n"
}

function Get-DeviceEpoch {
    $text = Read-Adb @('shell', 'date', '+%s')
    if ($DryRun) { return [long][Math]::Floor(([DateTimeOffset]::UtcNow).ToUnixTimeSeconds()) }
    if ($text.Trim() -notmatch '^\d+$') { throw "Could not read the device clock: $text" }
    return [long]$text.Trim()
}

function ConvertTo-UtcIso([long] $Epoch) {
    [DateTimeOffset]::FromUnixTimeSeconds($Epoch).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ss.000000Z')
}

function Get-QaPids {
    # pidof exits 1 with no output when Sonus QA is not running: no pids, not an error.
    try { $text = Read-Adb @('shell', 'pidof', $SonusQaPackage) }
    catch {
        if ("$_" -match 'pidof \S+ failed \(1\):\s*$') { return @() }
        throw
    }
    return @($text -split '\s+' | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ })
}

function Get-DeviceState {
    $battery = ConvertFrom-SonusBattery (Read-Adb @('shell', 'dumpsys', 'battery'))
    $thermal = ConvertFrom-SonusThermal (Read-Adb @('shell', 'dumpsys', 'thermalservice'))
    $storage = ConvertFrom-SonusDf (Read-Adb @('shell', 'df', '/data'))
    $memory = ConvertFrom-SonusMeminfo (Read-Adb @('shell', 'dumpsys', 'meminfo', $SonusQaPackage))
    [ordered]@{
        host_utc        = (Get-Date).ToUniversalTime().ToString('o')
        battery         = $battery
        thermal_status  = $thermal
        storage_data    = $storage
        qa_total_pss_kb = $memory
        qa_pids         = @(Get-QaPids)
    }
}

function Save-DeviceState([string] $Folder, [string] $Name) {
    $state = Get-DeviceState
    $path = Join-Path $Folder "device-state-$Name-$(Get-SonusStamp).json"
    if ($DryRun) { Write-Host "DRYRUN would write $path"; return $state }
    Write-SonusJson -Value $state -Path $path
    if ($null -ne $state.thermal_status -and $state.thermal_status -ge 3) {
        Write-Warning "Thermal status $($state.thermal_status) (severe or worse): stop condition in the QA plan §2."
    }
    return $state
}

function Assert-Serial {
    if (-not $Serial -or -not $Serial.Trim()) { throw 'Name the device with -Serial (exactly as adb devices lists it).' }
}

function Get-BlockDir {
    if (-not $BlockDir) { throw 'Give -BlockDir (the folder StartBlock created).' }
    if (-not (Test-Path -LiteralPath (Join-Path $BlockDir 'block.json'))) { throw "$BlockDir has no block.json." }
    return (Resolve-Path -LiteralPath $BlockDir).Path
}

# Two copies of the database through run-as; they must be identical.
# Both copies are kept with the evidence (they hold the QA library's song
# titles; the session folder stays on this computer).
function Save-QaDatabase([string] $Folder, $Since, $Until) {
    $dbFolder = Join-Path $Folder 'db'
    if (-not $DryRun -and -not (Test-Path -LiteralPath $dbFolder)) { New-Item -ItemType Directory -Path $dbFolder | Out-Null }
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $listing = Read-Adb @('shell', 'run-as', $SonusQaPackage, 'ls', '-l', 'databases')
        if (-not $DryRun) {
            if ($listing -notmatch '\ssonus_next\.db\s*(\n|$)') { throw 'Sonus QA has no database yet.' }
            $journal = [regex]::Match($listing, '\s(\d+)\s+\S+\s+\S+\s+sonus_next\.db-journal')
            if (($journal.Success -and [long]$journal.Groups[1].Value -gt 0) -or $listing -match 'sonus_next\.db-wal') {
                Write-Host "Attempt ${attempt}: the database is mid-write; waiting 3 s."
                Start-Sleep -Seconds 3
                continue
            }
        }
        $stamp = Get-SonusStamp
        $copies = foreach ($letter in 'a', 'b') {
            $copy = Join-Path $dbFolder "sonus_next-$stamp-$attempt$letter.db"
            Save-SonusQaAdbBinary -Adb $Adb -Serial $Serial -Arguments @('exec-out', 'run-as', $SonusQaPackage, 'cat', $SonusQaDatabase) -OutFile $copy -DryRun:$DryRun
            $copy
        }
        if ($DryRun) {
            Write-Host "DRYRUN $Python -I $extractor $($copies[0]) --out $(Join-Path $dbFolder 'db-extract.json') --since $Since --until $Until"
            return $null
        }
        $hashes = @($copies | ForEach-Object { Get-SonusFileSha256 $_ } | Select-Object -Unique)
        if ($hashes.Count -eq 1 -and (Get-Item -LiteralPath $copies[0]).Length -gt 0) {
            $out = Join-Path $dbFolder 'db-extract.json'
            if (Test-Path -LiteralPath $out) { $out = Join-Path $dbFolder "db-extract-$stamp.json" }
            $arguments = @('-I', $extractor, $copies[0], '--out', $out)
            if ($Since) { $arguments += @('--since', $Since) }
            if ($Until) { $arguments += @('--until', $Until) }
            & $Python @arguments | ForEach-Object { Write-Host $_ }
            if ($LASTEXITCODE -ne 0) { throw "extract_qa_db.py failed ($LASTEXITCODE)." }
            return $out
        }
        Write-Host "Attempt ${attempt}: the two copies differ (Sonus QA was writing); trying again."
        Start-Sleep -Seconds 3
    }
    throw 'Could not take two identical copies of the Sonus QA database in 3 attempts. Pause playback and retry ExtractDb.'
}

function Stop-Capture($Info) {
    if (-not $Info -or -not $Info.pid) { return }
    $process = Get-Process -Id $Info.pid -ErrorAction SilentlyContinue
    if (-not $process) { return }
    # Only the process this script started (same id and start time).
    if ($process.StartTime.ToUniversalTime().ToString('o') -ne $Info.started_utc) {
        Write-Warning "Process $($Info.pid) is not the capture started for this block; left alone."
        return
    }
    Stop-Process -Id $Info.pid
}

switch ($Action) {
    'NewSession' {
        $folderName = "$((Get-Date).ToString('yyyy-MM-dd'))-sonus-1-7-device-qa"
        if ($DryRun) { Write-Host "DRYRUN would create $(Join-Path $SessionRoot $folderName) (or $folderName-2, -3...)"; return }
        $folder = New-SonusUniqueDirectory -Parent $SessionRoot -Name $folderName
        foreach ($sub in '00-preflight', 'blocks') { New-Item -ItemType Directory -Path (Join-Path $folder $sub) | Out-Null }
        $frozenPresent = Test-Path -LiteralPath $SonusFrozenApk
        Write-SonusJson -Path (Join-Path $folder 'session.json') -Value ([ordered]@{
                kind         = 'sonus-1.7-device-qa-session'
                created_utc  = (Get-Date).ToUniversalTime().ToString('o')
                serial       = $Serial
                frozen_build = [ordered]@{
                    apk = $SonusFrozenApk; present = $frozenPresent
                    sha256 = $SonusFrozenApkSha256; versionCode = $SonusFrozenVersionCode; commit = $SonusFrozenCommit
                    signer_sha256 = $SonusDebugSignerSha256
                }
                tools        = 'tool/device_qa_1_7'
            })
        Write-Output $folder
    }
    'StartBlock' {
        Assert-Serial
        if (-not $SessionDir -or -not (Test-Path -LiteralPath (Join-Path $SessionDir 'session.json'))) { throw 'Give -SessionDir (made by -Action NewSession).' }
        if (-not ($Block -and $Label -and $Settings)) { throw 'StartBlock needs -Block, -Label and -Settings.' }
        if ($Settings -eq 'fusion' -and -not $Personality) { throw 'A Fusion block needs -Personality (subtle, balanced or bold).' }
        if ($Settings -eq 'crossfade' -and -not $CrossfadeSeconds) { throw 'A crossfade block needs -CrossfadeSeconds.' }
        $epoch = Get-DeviceEpoch
        $pids = @(Get-QaPids)
        $folderName = "{0:00}-{1}-{2}" -f [int]$Block, $Label, (Get-SonusStamp)
        $folder = if ($DryRun) { Join-Path $SessionDir "blocks\$folderName" } else { New-SonusUniqueDirectory -Parent (Join-Path $SessionDir 'blocks') -Name $folderName }
        if (-not $DryRun) { New-Item -ItemType Directory -Path (Join-Path $folder 'screenshots') | Out-Null }
        $state = Save-DeviceState $folder 'start'

        $format = @('-v', 'threadtime', '-v', 'year', '-v', 'UTC', '-T', "$epoch.000")
        $captures = @()
        $transitionsLog = Join-Path $folder 'logcat-transitions.txt'
        $p = Start-SonusQaAdbCapture -Adb $Adb -Serial $Serial -Arguments (@('logcat') + $format + @('-s') + $SonusQaLogTags) -OutFile $transitionsLog -DryRun:$DryRun
        if ($p) { $captures += [ordered]@{ file = 'logcat-transitions.txt'; pid = $p.Id; started_utc = $p.StartTime.ToUniversalTime().ToString('o') } }
        if ($pids.Count -ge 1) {
            $appLog = Join-Path $folder 'logcat-app.txt'
            $p = Start-SonusQaAdbCapture -Adb $Adb -Serial $Serial -Arguments (@('logcat') + $format + @("--pid=$($pids[0])")) -OutFile $appLog -DryRun:$DryRun
            if ($p) { $captures += [ordered]@{ file = 'logcat-app.txt'; pid = $p.Id; started_utc = $p.StartTime.ToUniversalTime().ToString('o') } }
        }
        elseif ($DryRun) {
            Write-Host "DRYRUN (when Sonus QA is running) adb -s $Serial logcat $($format -join ' ') --pid=<Sonus QA pid> > $(Join-Path $folder 'logcat-app.txt') (background)"
        }
        else {
            Write-Output 'Sonus QA is not running: only the tag-filtered capture was started (launch it with -Action Launch).'
        }
        $info = [ordered]@{
            kind           = 'sonus-1.7-device-qa-block'
            block          = $Block
            label          = $Label
            serial         = $Serial
            settings       = [ordered]@{ mode = $Settings; origin = $(if ($Settings -in 'crossfade', 'fusion') { $Settings } else { $null }); personality = $Personality; crossfadeSeconds = $CrossfadeSeconds; skipSilence = [bool]$SkipSilence }
            device_window  = [ordered]@{ since_epoch_s = $epoch; since_utc = ConvertTo-UtcIso $epoch; until_epoch_s = $null; until_utc = $null }
            host_started_utc = (Get-Date).ToUniversalTime().ToString('o')
            qa_pids        = $pids
            captures       = $captures
            log_files      = @('logcat-transitions.txt', 'logcat-app.txt', 'logcat-dump.txt')
            device_state_start = $state
        }
        if ($DryRun) { Write-Host "DRYRUN would write $(Join-Path $folder 'block.json')"; return }
        Write-SonusJson -Value $info -Path (Join-Path $folder 'block.json')
        if ($Block -in '2', '3') {
            $ratings = "transition,from_song,to_song,rating (natural/acceptable/unwanted),click,level_jump,early_cut,notes`n"
            [IO.File]::WriteAllText((Join-Path $folder 'owner-ratings.csv'), $ratings, [Text.UTF8Encoding]::new($false))
        }
        Save-SonusCommandLog -Folder $folder
        Write-Output $folder
    }
    'StopBlock' {
        Assert-Serial
        $folder = Get-BlockDir
        $info = Read-SonusJson (Join-Path $folder 'block.json')
        if ($info.device_window.until_utc) { throw "Block $folder was already stopped." }
        $epoch = Get-DeviceEpoch
        foreach ($capture in @($info.captures)) { if (-not $DryRun) { Stop-Capture $capture } }
        $dump = Join-Path $folder 'logcat-dump.txt'
        $since = [long]$info.device_window.since_epoch_s
        $dumpArgs = @('logcat', '-d', '-v', 'threadtime', '-v', 'year', '-v', 'UTC', '-T', "$since.000", '-s') + $SonusQaLogTags
        if ($DryRun) { Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments $dumpArgs -DryRun | Out-Null }
        else {
            $lines = Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments $dumpArgs
            [IO.File]::WriteAllText($dump, (($lines -join "`n") + "`n"), [Text.UTF8Encoding]::new($false))
        }
        $state = Save-DeviceState $folder 'end'
        $pids = @(@($info.qa_pids) + @($state.qa_pids) | Where-Object { $_ } | Select-Object -Unique)
        $sinceIso = $info.device_window.since_utc
        $untilIso = ConvertTo-UtcIso $epoch
        $extract = $null
        if (-not $SkipDb) { $extract = Save-QaDatabase $folder $sinceIso $untilIso }
        if ($DryRun) {
            Write-Host "DRYRUN would update $(Join-Path $folder 'block.json') and run $Python -I $analyser --block-dir $folder"
            return
        }
        # block.json is the block's own record: completed here, once.
        $updated = [ordered]@{}
        foreach ($p in $info.PSObject.Properties) { $updated[$p.Name] = $p.Value }
        $updated.device_window = [ordered]@{ since_epoch_s = $since; since_utc = $sinceIso; until_epoch_s = $epoch; until_utc = $untilIso }
        $updated.qa_pids = $pids
        $updated.host_stopped_utc = (Get-Date).ToUniversalTime().ToString('o')
        $updated.device_state_end = $state
        $updated.db_extract = $extract
        Write-SonusJson -Value $updated -Path (Join-Path $folder 'block.json') -Replace
        Save-SonusCommandLog -Folder $folder
        if (-not $SkipAnalysis) {
            & $Python -I $analyser --block-dir $folder
            Write-Output "Analyser exit code $LASTEXITCODE (0 = no failed check, 1 = a check failed)."
        }
    }
    'Screenshot' {
        Assert-Serial
        $folder = Get-BlockDir
        $front = Get-SonusForegroundPackage (Read-Adb @('shell', 'dumpsys', 'activity', 'activities'))
        if (-not $DryRun -and $front -cne $SonusQaPackage) {
            throw "Refused: the app in front is '$front', not Sonus QA. Screenshots are taken of Sonus QA only."
        }
        $shots = Join-Path $folder 'screenshots'
        $count = if (Test-Path -LiteralPath $shots) { @(Get-ChildItem -LiteralPath $shots -Filter '*.png').Count } else { 0 }
        $file = Join-Path $shots ("{0:000}-{1}-{2}.png" -f ($count + 1), $Name, (Get-SonusStamp))
        Save-SonusQaAdbBinary -Adb $Adb -Serial $Serial -Arguments @('exec-out', 'screencap', '-p') -OutFile $file -DryRun:$DryRun
        if (-not $DryRun) { Save-SonusCommandLog -Folder $folder; Write-Output $file }
    }
    'DeviceState' {
        Assert-Serial
        $folder = Get-BlockDir
        $state = Save-DeviceState $folder 'now'
        if (-not $DryRun) { Save-SonusCommandLog -Folder $folder; $state | ConvertTo-Json -Depth 4 }
    }
    'ExtractDb' {
        Assert-Serial
        $folder = Get-BlockDir
        $info = Read-SonusJson (Join-Path $folder 'block.json')
        $until = if ($info.device_window.until_utc) { $info.device_window.until_utc } else { ConvertTo-UtcIso (Get-DeviceEpoch) }
        $out = Save-QaDatabase $folder $info.device_window.since_utc $until
        if (-not $DryRun) { Save-SonusCommandLog -Folder $folder; Write-Output $out }
    }
    'Launch' {
        Assert-Serial
        Read-Adb @('shell', 'am', 'start', '-W', '-n', $SonusQaComponent) | Out-Null
        if (-not $DryRun) { Write-Output "Launched $SonusQaComponent." }
    }
}

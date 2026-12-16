# Sonus 1.7 device QA: shared constants, the adb guard and adb helpers.
# Dot-source it (Invoke-QaPreflight.ps1 and Invoke-QaEvidence.ps1 do).
#
# Every adb command these scripts send passes Test-SonusQaAdbArguments
# first. It allows a fixed list of command shapes and nothing else:
# - Sonus QA (com.sonus.sonus_next.qa) only;
# - production Sonus (com.sonus.sonus_next) ONLY for the read-only
#   `dumpsys package` identity check;
# - never uninstall, pm clear, settings, rotation, monkey, force-stop,
#   input, logcat -c, tar/app-data archives, preferences or other files.
# With -DryRun the commands are printed and never sent.

$SonusQaPackage = 'com.sonus.sonus_next.qa'
$SonusProdPackage = 'com.sonus.sonus_next'
$SonusQaComponent = 'com.sonus.sonus_next.qa/com.sonus.sonus_next.MainActivity'
$SonusQaDatabase = 'databases/sonus_next.db'

# The frozen QA build for the first device session
# (docs/sonus-1.7/SONUS_1_7_DEVICE_QA_PLAN.md §9).
$SonusFrozenApk = 'C:\Projects\Sonus\apk_builds\2026-12-16-qa-7bd5c9e6\app-qa-profile.apk'
$SonusFrozenApkSha256 = '7438b65f91efd924a1b7588c3e5e5a971132f7b977add6125b19837e9b020bc7'
$SonusFrozenVersionCode = 503471
$SonusFrozenCommit = '7bd5c9e60d5a872fc80a42592a8d051e6f5a3c55'
$SonusDebugSignerSha256 = '92dd91c7be6e2de9d3f98b62fb61802fc2eb12ce548116a632b119a3a30776ab'

$SonusQaLogTags = @('SonusTransition:V', 'flutter:V', 'AndroidRuntime:E')

# The APK hashes `adb install` may send. Only the frozen build unless a
# script is told otherwise with -ExpectedSha256 (a newly approved build).
$script:SonusApprovedApkSha256 = @($SonusFrozenApkSha256)

# Every adb command sent (or printed in a dry run) in this PowerShell
# session, so it can be saved with the evidence.
$script:SonusQaCommandLog = New-Object System.Collections.Generic.List[string]

function Get-SonusDefaultAdb {
    $sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } else { Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
    return (Join-Path $sdk 'platform-tools\adb.exe')
}

function Get-SonusFileSha256 {
    param([Parameter(Mandatory)] [string] $Path)
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

# Null when the adb arguments (everything after `-s <serial>`) are allowed;
# otherwise why they are refused.
function Test-SonusQaAdbArguments {
    param([Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Arguments)

    $a = @($Arguments)
    if ($a.Count -eq 0) { return 'empty adb command' }
    $line = $a -join ' '
    $qa = [regex]::Escape($SonusQaPackage)

    switch -CaseSensitive ($a[0]) {
        'devices' { if ($a.Count -eq 1) { return $null } }
        'shell' {
            $rest = @($a | Select-Object -Skip 1)
            $text = $rest -join ' '
            if ($rest.Count -eq 3 -and $rest[0] -eq 'dumpsys' -and $rest[1] -eq 'package' -and
                ($rest[2] -ceq $SonusQaPackage -or $rest[2] -ceq $SonusProdPackage)) {
                return $null  # read-only identity (production allowed here only)
            }
            if ($text -match '^getprop ro\.[A-Za-z0-9_.]+$') { return $null }
            if ($text -ceq 'dumpsys battery' -or $text -ceq 'dumpsys thermalservice' -or
                $text -ceq 'dumpsys activity activities' -or $text -ceq 'df /data' -or $text -ceq 'date +%s') {
                return $null
            }
            if ($text -ceq "dumpsys meminfo $SonusQaPackage" -or $text -ceq "pidof $SonusQaPackage" -or
                $text -ceq "pm path $SonusQaPackage") {
                return $null
            }
            if ($text -ceq "am start -n $SonusQaComponent" -or $text -ceq "am start -W -n $SonusQaComponent") { return $null }
            if ($text -ceq "run-as $SonusQaPackage ls -l databases") { return $null }
        }
        'exec-out' {
            $text = (@($a | Select-Object -Skip 1)) -join ' '
            if ($text -ceq "run-as $SonusQaPackage cat $SonusQaDatabase") { return $null }
            if ($text -ceq 'screencap -p') { return $null }
        }
        'pull' {
            if ($a.Count -eq 3 -and $a[1] -cmatch "^/data/app/([^/]+/)?$qa-[^/]+/base\.apk$") { return $null }
        }
        'install' {
            if ($a.Count -eq 3 -and $a[1] -ceq '-r' -and $a[2] -like '*.apk') {
                if (-not (Test-Path -LiteralPath $a[2] -PathType Leaf)) { return "APK not found: $($a[2])" }
                $hash = Get-SonusFileSha256 $a[2]
                if ($script:SonusApprovedApkSha256 -notcontains $hash) { return "APK SHA-256 $hash is not an approved build" }
                return $null
            }
        }
        'logcat' {
            $i = 1
            $ok = $true
            while ($i -lt $a.Count) {
                $x = $a[$i]
                if ($x -ceq '-v' -and $i + 1 -lt $a.Count -and $a[$i + 1] -cmatch '^(threadtime|year|UTC|usec|epoch|uid)$') { $i += 2; continue }
                if ($x -ceq '-T' -and $i + 1 -lt $a.Count -and $a[$i + 1] -match '^\d+(\.\d+)?$') { $i += 2; continue }
                if ($x -ceq '-b' -and $i + 1 -lt $a.Count -and $a[$i + 1] -cmatch '^(main|system|crash)$') { $i += 2; continue }
                if ($x -ceq '-d' -or $x -ceq '-s') { $i++; continue }
                if ($x -cmatch '^--pid=\d+$') { $i++; continue }
                if ($x -cmatch '^([A-Za-z0-9_]+|\*):[VDIWEFS]$') { $i++; continue }
                $ok = $false
                break
            }
            if ($ok) { return $null }
        }
    }
    return "refused: adb $line"
}

# Text output of an allowed adb command for -Serial. With -DryRun it is
# printed and an empty result returned.
function Invoke-SonusQaAdb {
    param(
        [Parameter(Mandatory)] [string] $Adb,
        [Parameter(Mandatory)] [string] $Serial,
        [Parameter(Mandatory)] [string[]] $Arguments,
        [switch] $DryRun,
        [switch] $NoSerial
    )

    $refusal = Test-SonusQaAdbArguments $Arguments
    if ($refusal) { throw "Sonus QA guard: $refusal" }
    # @(...) keeps a one-word command an array (a bare string would be
    # splatted one character at a time).
    $all = @(if ($NoSerial) { $Arguments } else { @('-s', $Serial) + $Arguments })
    $shown = "adb $($all -join ' ')"
    if ($DryRun) {
        $script:SonusQaCommandLog.Add("DRYRUN $shown")
        Write-Host "DRYRUN $shown"
        return @()
    }
    $script:SonusQaCommandLog.Add("RUN $shown")
    $ErrorActionPreference = 'Continue'
    $output = @(& $Adb @all 2>&1 | ForEach-Object { "$_" })
    if ($LASTEXITCODE -ne 0) { throw "$shown failed ($LASTEXITCODE): $($output -join ' ')" }
    return $output
}

function ConvertTo-SonusProcessArguments {
    param([string[]] $Arguments)
    ($Arguments | ForEach-Object { if ($_ -match '[\s"*]' -or -not $_) { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
}

# A ProcessStartInfo for adb (or a .ps1 stand-in used by the tests).
function New-SonusAdbStartInfo {
    param([string] $Adb, [string[]] $All)
    $start = New-Object Diagnostics.ProcessStartInfo
    if ($Adb -like '*.ps1') {
        $literals = ($All | ForEach-Object { "'" + ($_ -replace "'", "''") + "'" }) -join ' '
        $command = "& '$($Adb -replace "'", "''")' $literals; exit `$LASTEXITCODE"
        $start.FileName = 'powershell.exe'
        $start.Arguments = '-NoProfile -ExecutionPolicy Bypass -EncodedCommand ' +
            [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    }
    else {
        $start.FileName = $Adb
        $start.Arguments = ConvertTo-SonusProcessArguments $All
    }
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    return $start
}

# Binary output of an allowed adb command written to a new file byte for
# byte (PowerShell's pipeline would re-encode it).
function Save-SonusQaAdbBinary {
    param(
        [Parameter(Mandatory)] [string] $Adb,
        [Parameter(Mandatory)] [string] $Serial,
        [Parameter(Mandatory)] [string[]] $Arguments,
        [Parameter(Mandatory)] [string] $OutFile,
        [switch] $DryRun
    )

    $refusal = Test-SonusQaAdbArguments $Arguments
    if ($refusal) { throw "Sonus QA guard: $refusal" }
    $all = @('-s', $Serial) + $Arguments
    $shown = "adb $($all -join ' ') > $OutFile"
    if ($DryRun) {
        $script:SonusQaCommandLog.Add("DRYRUN $shown")
        Write-Host "DRYRUN $shown"
        return
    }
    if (Test-Path -LiteralPath $OutFile) { throw "$OutFile exists; evidence is never overwritten." }
    $script:SonusQaCommandLog.Add("RUN $shown")
    $start = New-SonusAdbStartInfo -Adb $Adb -All $all
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $process = [Diagnostics.Process]::Start($start)
    $errors = $process.StandardError.ReadToEndAsync()
    $file = [IO.File]::Open($OutFile, 'CreateNew', 'Write')
    try { $process.StandardOutput.BaseStream.CopyTo($file) } finally { $file.Dispose() }
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) { throw "$shown failed ($($process.ExitCode)): $($errors.Result)" }
}

# Starts a long-running allowed adb command (logcat) with its output
# streamed to a new file. Returns the process, or $null in a dry run.
function Start-SonusQaAdbCapture {
    param(
        [Parameter(Mandatory)] [string] $Adb,
        [Parameter(Mandatory)] [string] $Serial,
        [Parameter(Mandatory)] [string[]] $Arguments,
        [Parameter(Mandatory)] [string] $OutFile,
        [switch] $DryRun
    )

    $refusal = Test-SonusQaAdbArguments $Arguments
    if ($refusal) { throw "Sonus QA guard: $refusal" }
    $all = @('-s', $Serial) + $Arguments
    $shown = "adb $($all -join ' ') > $OutFile (background)"
    if ($DryRun) {
        $script:SonusQaCommandLog.Add("DRYRUN $shown")
        Write-Host "DRYRUN $shown"
        return $null
    }
    if (Test-Path -LiteralPath $OutFile) { throw "$OutFile exists; evidence is never overwritten." }
    $script:SonusQaCommandLog.Add("RUN $shown")
    $start = New-SonusAdbStartInfo -Adb $Adb -All $all
    if ($start.FileName -eq 'powershell.exe') {
        $process = Start-Process -FilePath 'powershell.exe' -ArgumentList $start.Arguments -RedirectStandardOutput $OutFile -RedirectStandardError "$OutFile.stderr" -WindowStyle Hidden -PassThru
    }
    else {
        $process = Start-Process -FilePath $Adb -ArgumentList $start.Arguments -RedirectStandardOutput $OutFile -RedirectStandardError "$OutFile.stderr" -WindowStyle Hidden -PassThru
    }
    return $process
}

# ------------------------------------------------------------------ parsing

# The identity fields of one package from `dumpsys package <name>`.
function ConvertFrom-SonusPackageDump {
    param([Parameter(Mandatory)] [AllowEmptyString()] [string] $Dump, [Parameter(Mandatory)] [string] $Package)

    $lines = $Dump -split "`r?`n"
    $header = "Package [$Package]"
    $start = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].Trim().StartsWith($header)) { $start = $i; break }
    }
    if ($start -lt 0) {
        return [ordered]@{ package = $Package; installed = $false }
    }
    $indent = $lines[$start].Length - $lines[$start].TrimStart().Length
    $section = New-Object System.Collections.Generic.List[string]
    for ($i = $start + 1; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line.Trim() -eq '') { continue }
        $lead = $line.Length - $line.TrimStart().Length
        if ($lead -le $indent) { break }
        $section.Add($line)
    }
    $text = $section -join "`n"
    function Get-Field([string] $pattern) {
        $m = [regex]::Match($text, $pattern)
        if ($m.Success) { return $m.Groups[1].Value.Trim() }
        return $null
    }
    $code = Get-Field 'versionCode=(\d+)'
    # The PackageSignatures{...} object id differs between dumps; only the
    # digests and scheme version identify the signer.
    $signatureLine = Get-Field '(?m)^\s*signatures=([^\r\n]+)'
    $digests = if ($signatureLine) { [regex]::Match($signatureLine, '\bsignatures:\[([^\]]*)\]').Groups[1].Value } else { $null }
    $scheme = if ($signatureLine) { [regex]::Match($signatureLine, 'version:(\d+)').Groups[1].Value } else { $null }
    [ordered]@{
        package          = $Package
        installed        = $true
        versionCode      = if ($code) { [long]$code } else { $null }
        versionName      = Get-Field 'versionName=([^\r\n]+)'
        firstInstallTime = Get-Field 'firstInstallTime=([^\r\n]+)'
        lastUpdateTime   = Get-Field 'lastUpdateTime=([^\r\n]+)'
        signatureDigests = $digests
        signatureScheme  = $scheme
        pkgFlags         = Get-Field 'pkgFlags=([^\r\n]+)'
        codePath         = Get-Field 'codePath=([^\r\n]+)'
    }
}

function ConvertFrom-SonusBattery {
    param([string] $Text)
    $get = { param($k) $m = [regex]::Match($Text, "(?m)^\s*$([regex]::Escape($k)):\s*(.+)$"); if ($m.Success) { $m.Groups[1].Value.Trim() } else { $null } }
    [ordered]@{
        level          = & $get 'level'
        status         = & $get 'status'
        ac_powered     = & $get 'AC powered'
        usb_powered    = & $get 'USB powered'
        temperature_dC = & $get 'temperature'
    }
}

function ConvertFrom-SonusThermal {
    param([string] $Text)
    $m = [regex]::Match($Text, 'Thermal Status:\s*(\d+)')
    if ($m.Success) { return [int]$m.Groups[1].Value }
    return $null
}

function ConvertFrom-SonusDf {
    param([string] $Text)
    $row = @($Text -split "`r?`n" | Where-Object { $_ -match '\s/data\s*$' -or $_ -match '^\S+\s+\d+\s+\d+\s+\d+' } | Select-Object -Last 1)
    if (-not $row) { return $null }
    $f = $row[0] -split '\s+'
    [ordered]@{ filesystem = $f[0]; size_k = $f[1]; used_k = $f[2]; available_k = $f[3]; use = $f[4] }
}

function ConvertFrom-SonusMeminfo {
    param([string] $Text)
    $m = [regex]::Match($Text, 'TOTAL PSS:\s*(\d+)')
    if (-not $m.Success) { $m = [regex]::Match($Text, '(?m)^\s*TOTAL\s+(\d+)') }
    if ($m.Success) { return [long]$m.Groups[1].Value }
    return $null
}

function Get-SonusForegroundPackage {
    param([string] $Text)
    $m = [regex]::Match($Text, '(?:topResumedActivity|mResumedActivity|ResumedActivity)[:=]\s*ActivityRecord\{\S+ \S+ ([A-Za-z0-9_.]+)/')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}

# ------------------------------------------------------------------ files

function Write-SonusJson {
    param([Parameter(Mandatory)] $Value, [Parameter(Mandatory)] [string] $Path, [switch] $Replace)
    if (-not $Replace -and (Test-Path -LiteralPath $Path)) { throw "$Path exists; evidence is never overwritten." }
    $json = $Value | ConvertTo-Json -Depth 8
    [IO.File]::WriteAllText($Path, $json + "`n", [Text.UTF8Encoding]::new($false))
}

function Read-SonusJson {
    param([Parameter(Mandatory)] [string] $Path)
    [IO.File]::ReadAllText($Path) | ConvertFrom-Json
}

function Get-SonusStamp { (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss') }

# A new folder named $Name under $Parent ("-2", "-3"... when taken).
function New-SonusUniqueDirectory {
    param([Parameter(Mandatory)] [string] $Parent, [Parameter(Mandatory)] [string] $Name)
    if (-not (Test-Path -LiteralPath $Parent)) { New-Item -ItemType Directory -Path $Parent -Force | Out-Null }
    for ($n = 1; $n -lt 100; $n++) {
        $path = Join-Path $Parent $(if ($n -eq 1) { $Name } else { "$Name-$n" })
        if (-not (Test-Path -LiteralPath $path)) {
            New-Item -ItemType Directory -Path $path | Out-Null
            return $path
        }
    }
    throw "No free folder name for $Name under $Parent."
}

function Save-SonusCommandLog {
    param([Parameter(Mandatory)] [string] $Folder)
    if ($script:SonusQaCommandLog.Count -eq 0) { return }
    $path = Join-Path $Folder 'adb-commands.log'
    $stamp = (Get-Date).ToUniversalTime().ToString('o')
    $lines = @($script:SonusQaCommandLog | ForEach-Object { "$stamp $_" })
    [IO.File]::AppendAllText($path, ($lines -join "`n") + "`n", [Text.UTF8Encoding]::new($false))
    $script:SonusQaCommandLog.Clear()
}

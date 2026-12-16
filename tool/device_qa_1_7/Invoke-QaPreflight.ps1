param(
    # Snapshot: record production and Sonus QA identity (read-only).
    # Compare:  diff two snapshots offline; fails on ANY production change.
    # Install:  check the APK, pull the installed QA APK for rollback,
    #           then install the frozen QA build (only with -Execute).
    # RollbackPull: copy the installed Sonus QA APK to the session (read-only).
    [Parameter(Mandatory)] [ValidateSet('Snapshot', 'Compare', 'Install', 'RollbackPull')] [string] $Mode,
    # The device exactly as `adb devices` lists it (not needed for Compare).
    [string] $Serial,
    # The session folder from Invoke-QaEvidence.ps1 -Action NewSession.
    [string] $SessionDir,
    # A short name for the snapshot: before, after-install, close...
    [string] $Label = 'snapshot',
    [string] $Before,
    [string] $After,
    [string] $Apk = $null,
    [ValidatePattern('^[0-9a-f]{64}$')] [string] $ExpectedSha256 = $null,
    [long] $ExpectedVersionCode = 0,
    # Install really runs only with -Execute (and without -DryRun).
    [switch] $Execute,
    [switch] $DryRun,
    [string] $Adb
)

# Sonus 1.7 device QA, Block 0 and Block 8 (docs/sonus-1.7/
# SONUS_1_7_DEVICE_QA_ACCEPTANCE.md). Production Sonus is only ever read
# with `dumpsys package`; it is never installed, launched or changed.

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'SonusDeviceQa.ps1')

if (-not $Apk) { $Apk = $SonusFrozenApk }
if (-not $ExpectedSha256) { $ExpectedSha256 = $SonusFrozenApkSha256 }
if (-not $ExpectedVersionCode) { $ExpectedVersionCode = $SonusFrozenVersionCode }
if (-not $Adb) { $Adb = Get-SonusDefaultAdb }
$script:SonusApprovedApkSha256 = @($ExpectedSha256)

# Fields that must never change for production.
$ProdFields = @('installed', 'versionCode', 'versionName', 'firstInstallTime', 'lastUpdateTime', 'signatureDigests', 'signatureScheme', 'codePath')

function Assert-Device {
    $devices = Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments @('devices') -NoSerial -DryRun:$DryRun
    if ($DryRun) { return }
    $devices = @(($devices -join "`n") -split "`r?`n")
    $listed = @($devices | Where-Object { $_ -match "^$([regex]::Escape($Serial))\s+(\S+)" } | ForEach-Object { ($_ -split '\s+')[1] })
    if ($listed.Count -ne 1 -or $listed[0] -ne 'device') {
        throw "Device $Serial is not connected and authorised (adb devices: $($devices -join '; '))."
    }
}

function Get-PackageIdentity([string] $Package) {
    $dump = (Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments @('shell', 'dumpsys', 'package', $Package) -DryRun:$DryRun) -join "`n"
    if ($DryRun) { return [ordered]@{ package = $Package; dryRun = $true } }
    return ConvertFrom-SonusPackageDump -Dump $dump -Package $Package
}

function Get-Snapshot([string] $Name) {
    Assert-Device
    $read = { param($arguments) (Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments $arguments -DryRun:$DryRun) -join "`n" }
    $prod = Get-PackageIdentity $SonusProdPackage
    $qa = Get-PackageIdentity $SonusQaPackage
    $model = & $read @('shell', 'getprop', 'ro.product.model')
    $build = & $read @('shell', 'getprop', 'ro.build.fingerprint')
    $battery = ConvertFrom-SonusBattery (& $read @('shell', 'dumpsys', 'battery'))
    $thermal = ConvertFrom-SonusThermal (& $read @('shell', 'dumpsys', 'thermalservice'))
    $storage = ConvertFrom-SonusDf (& $read @('shell', 'df', '/data'))
    $deviceEpoch = & $read @('shell', 'date', '+%s')
    [ordered]@{
        kind            = 'sonus-1.7-device-identity'
        label           = $Name
        serial          = $Serial
        host_utc        = (Get-Date).ToUniversalTime().ToString('o')
        device_epoch_s  = $deviceEpoch.Trim()
        model           = $model.Trim()
        build           = $build.Trim()
        production      = $prod
        qa              = $qa
        battery         = $battery
        thermal_status  = $thermal
        storage_data    = $storage
        frozen_build    = [ordered]@{ apk = $SonusFrozenApk; sha256 = $SonusFrozenApkSha256; versionCode = $SonusFrozenVersionCode; commit = $SonusFrozenCommit }
    }
}

function Save-Snapshot($Snapshot, [string] $Name) {
    $folder = Join-Path $SessionDir '00-preflight'
    if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder | Out-Null }
    $path = Join-Path $folder "identity-$Name-$(Get-SonusStamp).json"
    if ($DryRun) {
        Write-Host "DRYRUN would write $path"
        return $null
    }
    Write-SonusJson -Value $Snapshot -Path $path
    Save-SonusCommandLog -Folder $folder
    Write-Output "Snapshot $Name -> $path"
    Write-Output "  production: installed=$($Snapshot.production.installed) versionCode=$($Snapshot.production.versionCode) lastUpdate=$($Snapshot.production.lastUpdateTime)"
    Write-Output "  Sonus QA:   installed=$($Snapshot.qa.installed) versionCode=$($Snapshot.qa.versionCode) lastUpdate=$($Snapshot.qa.lastUpdateTime)"
    return $path
}

# Differences between two production identities (empty when identical).
function Compare-Production($A, $B) {
    $diff = @()
    foreach ($f in $ProdFields) {
        $x = "$($A.$f)"; $y = "$($B.$f)"
        if ($x -cne $y) { $diff += [ordered]@{ field = $f; before = $x; after = $y } }
    }
    return , $diff
}

function Assert-ProductionUnchanged($A, $B, [string] $Where) {
    $diff = Compare-Production $A $B
    if ($diff.Count -gt 0) {
        $text = ($diff | ForEach-Object { "$($_.field): '$($_.before)' -> '$($_.after)'" }) -join '; '
        throw "STOP THE SESSION: production Sonus identity changed ($Where): $text"
    }
}

function Save-RollbackApk {
    param([switch] $Preview)
    $folder = Join-Path $SessionDir '00-preflight\rollback'
    if ($Preview -or $DryRun) {
        Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments @('shell', 'pm', 'path', $SonusQaPackage) -DryRun | Out-Null
        Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments @('pull', "/data/app/~~<id>/$SonusQaPackage-<id>/base.apk", (Join-Path $folder 'qa-installed-base-<stamp>.apk')) -DryRun | Out-Null
        return $null
    }
    $paths = @(Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments @('shell', 'pm', 'path', $SonusQaPackage) |
            Where-Object { $_ -match '^package:.*/base\.apk$' })
    if ($paths.Count -ne 1) { throw "Could not find the installed Sonus QA APK (pm path: $($paths -join '; '))." }
    if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder -Force | Out-Null }
    $local = Join-Path $folder "qa-installed-base-$(Get-SonusStamp).apk"
    Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments @('pull', ($paths[0] -replace '^package:', ''), $local) | Out-Null
    if (-not (Test-Path -LiteralPath $local) -or (Get-Item -LiteralPath $local).Length -eq 0) { throw 'The rollback copy of Sonus QA is missing or empty.' }
    $hash = Get-SonusFileSha256 $local
    Write-SonusJson -Value ([ordered]@{ apk = $local; sha256 = $hash; pulled_utc = (Get-Date).ToUniversalTime().ToString('o') }) -Path "$local.json"
    Write-Output "Rollback copy of the installed Sonus QA: $local ($hash)"
    return $local
}

function Assert-ApkApproved {
    if (-not (Test-Path -LiteralPath $Apk -PathType Leaf)) { throw "APK not found: $Apk" }
    $hash = Get-SonusFileSha256 $Apk
    if ($hash -ne $ExpectedSha256) {
        throw "The APK's SHA-256 is $hash, not the approved $ExpectedSha256. Nothing was installed."
    }
    Write-Output "APK $Apk matches the approved SHA-256 $hash (versionCode $ExpectedVersionCode)."
}

if ($Mode -ne 'Compare') {
    if (-not $Serial -or -not $Serial.Trim()) { throw 'Name the device with -Serial (exactly as adb devices lists it).' }
    if (-not $SessionDir) { throw 'Give -SessionDir (create one with Invoke-QaEvidence.ps1 -Action NewSession).' }
    if (-not (Test-Path -LiteralPath $SessionDir -PathType Container)) { throw "Session folder not found: $SessionDir" }
}

switch ($Mode) {
    'Snapshot' {
        $snapshot = Get-Snapshot $Label
        Save-Snapshot $snapshot $Label
    }
    'Compare' {
        if (-not ($Before -and $After)) { throw 'Compare needs -Before and -After snapshot files.' }
        $a = Read-SonusJson $Before
        $b = Read-SonusJson $After
        $diff = Compare-Production $a.production $b.production
        $qaChanged = @()
        foreach ($f in $ProdFields) { if ("$($a.qa.$f)" -cne "$($b.qa.$f)") { $qaChanged += "$f '$($a.qa.$f)' -> '$($b.qa.$f)'" } }
        $result = [ordered]@{
            before = $Before; after = $After
            production_unchanged = ($diff.Count -eq 0)
            production_differences = $diff
            qa_changes = $qaChanged
            compared_utc = (Get-Date).ToUniversalTime().ToString('o')
        }
        $out = [IO.Path]::Combine([IO.Path]::GetDirectoryName($After), "compare-$(Get-SonusStamp).json")
        if (-not (Test-Path -LiteralPath $out)) { Write-SonusJson -Value $result -Path $out }
        if ($qaChanged.Count) { Write-Output "Sonus QA changed: $($qaChanged -join '; ')" }
        if ($diff.Count -gt 0) {
            $text = ($diff | ForEach-Object { "$($_.field): '$($_.before)' -> '$($_.after)'" }) -join '; '
            throw "STOP THE SESSION: production Sonus identity changed: $text (report $out)"
        }
        Write-Output "Production Sonus unchanged ($($ProdFields -join ', ')). Report $out"
    }
    'RollbackPull' {
        Assert-Device
        Save-RollbackApk
        if (-not $DryRun) { Save-SonusCommandLog -Folder (Join-Path $SessionDir '00-preflight') }
    }
    'Install' {
        Assert-ApkApproved
        $pre = Get-Snapshot 'pre-install'
        $live = $Execute -and -not $DryRun
        if (-not $DryRun) {
            if (-not $pre.production.installed) { Write-Output 'Production Sonus is not installed on this device (recorded).' }
            if (-not $pre.qa.installed) { throw 'Sonus QA is not installed; this script only updates it in place. A fresh install needs the owner''s OK.' }
            if ($pre.qa.versionCode -ge $ExpectedVersionCode) {
                throw "Sonus QA on the device is versionCode $($pre.qa.versionCode); the APK is $ExpectedVersionCode. Downgrades and reinstalls are never done."
            }
            Save-Snapshot $pre 'pre-install' | Out-Null
        }
        if (-not $live) {
            Save-RollbackApk -Preview | Out-Null
            Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments @('install', '-r', $Apk) -DryRun | Out-Null
            Write-Output 'Install not run: this is a dry run (add -Execute, without -DryRun, once the owner has authorised the session).'
            return
        }
        Save-RollbackApk
        $result = (Invoke-SonusQaAdb -Adb $Adb -Serial $Serial -Arguments @('install', '-r', $Apk)) -join "`n"
        if ($result -notmatch '(^|\n)Success\s*$') { throw "adb install did not report Success: $result" }
        $post = Get-Snapshot 'after-install'
        Save-Snapshot $post 'after-install' | Out-Null
        Assert-ProductionUnchanged $pre.production $post.production 'during the install'
        if ($post.qa.versionCode -ne $ExpectedVersionCode) { throw "Sonus QA reports versionCode $($post.qa.versionCode), not $ExpectedVersionCode." }
        if ($post.qa.firstInstallTime -ne $pre.qa.firstInstallTime) {
            throw "Sonus QA's first install time changed ($($pre.qa.firstInstallTime) -> $($post.qa.firstInstallTime)): not updated in place."
        }
        Save-SonusCommandLog -Folder (Join-Path $SessionDir '00-preflight')
        Write-Output "Installed Sonus QA versionCode $ExpectedVersionCode in place; production unchanged."
    }
}

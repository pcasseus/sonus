# A stand-in for adb used ONLY by Test-DeviceQaScripts.ps1. It never talks
# to a device. Every call is appended to $env:FAKE_ADB_LOG; answers come
# from files in $env:FAKE_ADB_STATE:
#   prod-dump.txt, qa-dump.txt   dumpsys package output
#   epoch.txt                    `date +%s`
#   foreground.txt               dumpsys activity activities
#   qa.db                        bytes for `exec-out run-as ... cat`
#   logcat.txt                   lines for logcat
#   install-changes-prod.txt     present: a simulated install also changes production
#   not-running.txt              present: Sonus QA has no process (pidof exits 1)

$ErrorActionPreference = 'Stop'
$state = $env:FAKE_ADB_STATE
$argsList = @($args | ForEach-Object { "$_" })
if ($env:FAKE_ADB_LOG) { [IO.File]::AppendAllText($env:FAKE_ADB_LOG, ($argsList -join ' ') + "`n") }

if ($argsList[0] -eq '-s') { $argsList = @($argsList | Select-Object -Skip 2) }
$line = $argsList -join ' '

function Out-File-Text([string] $name) { Get-Content -LiteralPath (Join-Path $state $name) -Raw }

switch -Regex ($line) {
    '^devices$' { Write-Output "List of devices attached`nFAKE123`tdevice"; exit 0 }
    '^shell dumpsys package com\.sonus\.sonus_next$' { Write-Output (Out-File-Text 'prod-dump.txt'); exit 0 }
    '^shell dumpsys package com\.sonus\.sonus_next\.qa$' { Write-Output (Out-File-Text 'qa-dump.txt'); exit 0 }
    '^shell getprop ro\.product\.model$' { Write-Output 'Fake Phone'; exit 0 }
    '^shell getprop ' { Write-Output 'fake/fingerprint'; exit 0 }
    '^shell date \+%s$' { Write-Output (Out-File-Text 'epoch.txt').Trim(); exit 0 }
    '^shell dumpsys battery$' { Write-Output "Current Battery Service state:`n  AC powered: false`n  USB powered: true`n  status: 2`n  level: 81`n  temperature: 301"; exit 0 }
    '^shell dumpsys thermalservice$' { Write-Output "IsStatusOverride: false`nThermal Status: 0"; exit 0 }
    '^shell df /data$' { Write-Output "Filesystem     1K-blocks     Used Available Use% Mounted on`n/dev/block/dm-9 113071528 80000000  33071528  71% /data"; exit 0 }
    '^shell dumpsys meminfo ' { Write-Output "Applications Memory Usage`n           TOTAL PSS:   234567            TOTAL RSS:   300000"; exit 0 }
    '^shell pidof ' {
        if (Test-Path (Join-Path $state 'not-running.txt')) { exit 1 }
        Write-Output '4321'; exit 0
    }
    '^shell dumpsys activity activities$' { Write-Output (Out-File-Text 'foreground.txt'); exit 0 }
    '^shell am start ' { Write-Output 'Starting: Intent { cmp=com.sonus.sonus_next.qa/com.sonus.sonus_next.MainActivity }'; exit 0 }
    '^shell pm path com\.sonus\.sonus_next\.qa$' { Write-Output 'package:/data/app/~~abc==/com.sonus.sonus_next.qa-xyz==/base.apk'; exit 0 }
    '^shell run-as com\.sonus\.sonus_next\.qa ls -l databases$' {
        Write-Output "total 8`n-rw-rw---- 1 u0_a1 u0_a1 4096 2026-12-20 10:00 sonus_next.db`n-rw------- 1 u0_a1 u0_a1 0 2026-12-20 10:00 sonus_next.db-journal"
        exit 0
    }
    '^pull ' {
        [IO.File]::WriteAllBytes($argsList[2], [byte[]](1, 2, 3, 4, 5))
        Write-Output "$($argsList[1]): 1 file pulled"
        exit 0
    }
    '^install -r ' {
        $dump = Out-File-Text 'qa-dump.txt'
        $dump = $dump -replace 'versionCode=\d+', 'versionCode=503471' -replace 'lastUpdateTime=[^\r\n]+', 'lastUpdateTime=2026-12-20 10:05:00'
        [IO.File]::WriteAllText((Join-Path $state 'qa-dump.txt'), $dump)
        if (Test-Path (Join-Path $state 'install-changes-prod.txt')) {
            $prod = (Out-File-Text 'prod-dump.txt') -replace 'lastUpdateTime=[^\r\n]+', 'lastUpdateTime=2026-12-20 10:05:00'
            [IO.File]::WriteAllText((Join-Path $state 'prod-dump.txt'), $prod)
        }
        Write-Output "Performing Streamed Install`nSuccess"
        exit 0
    }
    '^exec-out run-as com\.sonus\.sonus_next\.qa cat databases/sonus_next\.db$' {
        $bytes = [IO.File]::ReadAllBytes((Join-Path $state 'qa.db'))
        $out = [Console]::OpenStandardOutput()
        $out.Write($bytes, 0, $bytes.Length)
        $out.Flush()
        exit 0
    }
    '^exec-out screencap -p$' {
        $bytes = [byte[]](0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)
        $out = [Console]::OpenStandardOutput()
        $out.Write($bytes, 0, $bytes.Length)
        $out.Flush()
        exit 0
    }
    '^logcat ' { Write-Output (Out-File-Text 'logcat.txt'); exit 0 }
}
Write-Output "fake adb: unexpected command: $line"
exit 99

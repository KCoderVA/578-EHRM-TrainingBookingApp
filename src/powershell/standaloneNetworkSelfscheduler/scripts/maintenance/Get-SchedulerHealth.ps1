# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: checks a live share and reports OK / Warn / Fail for code, schedule, ledger, seats, locks,
  inbox (option A/C) and recent log activity. -Fix repairs the safe things.
.DESCRIPTION
  Uses the repo's copy of the library, never code from the share (any employee can edit the share, so the
  developer's PC must not run it). Checks:
    code      share files match publish.json (spots edited, missing or extra files)
    config    readable; variant matches publish.json
    schedule  data\schedule.json present
    ledger    unreadable lines, torn last line, rows for sessions no longer on the schedule
    seats     the published snapshot equals a fresh recount of the ledger            (-Fix: republish)
    locks     stale lock, ticket or probe files left by a PC that crashed or lost the network  (-Fix: remove)
    inbox     option A/C requests waiting too long, abandoned .part files             (-Fix: ingest / remove)
    activity  submits and errors in the last -LogHours hours, PCs that used it
  Exit code: 0 all OK, 1 warnings, 2 failures (for Task Scheduler or Invoke-DailyMaintenance.ps1).
.EXAMPLE
  .\Get-SchedulerHealth.ps1 -ShareRoot '\\server\share\Informatics\EHRMScheduler_B'
.EXAMPLE
  .\Get-SchedulerHealth.ps1 -Fix -OutFile ..\..\local\health.json
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible. Read-only unless -Fix.
#>
[CmdletBinding()]
param([string]$ShareRoot, [switch]$Fix, [int]$LogHours = 24, [string]$OutFile, [switch]$PassThru)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../common/DevCommon.ps1')
$ShareRoot = Resolve-DevShareRoot -ShareRoot $ShareRoot -MustExist
$variant = Resolve-DevVariant -ShareRoot $ShareRoot
$srcLib = Join-Path (Get-VariantSourceRoot -Variant $variant) 'lib'
. (Join-Path $srcLib 'SchedulerCommon.ps1')
. (Join-Path $srcLib 'VariantWriter.ps1')

$results = New-Object System.Collections.ArrayList
function Add-Result([string]$Area, [string]$Status, [string]$Detail) {
    [void]$results.Add([pscustomobject][ordered]@{ Area = $Area; Status = $Status; Detail = $Detail })
}
function Format-List5([object[]]$Items) {
    $a = @($Items); $t = ($a | Select-Object -First 5) -join ', '
    if ($a.Count -gt 5) { $t += " (+$($a.Count - 5) more)" }
    return $t
}

# ---- code
$pub = Read-JsonFile -Path (Join-Path $ShareRoot 'publish.json')
if ($null -eq $pub) { Add-Result 'code' 'Warn' 'No publish.json: publish with scripts/deploy/Publish-ToShare.ps1 so edits can be detected.' }
else {
    $diff = Compare-DevFileManifest -Root $ShareRoot -Expected @($pub.files)
    if ($diff.Count -eq 0) { Add-Result 'code' 'OK' ("{0} files match publish.json (v{1}, published {2} by {3})." -f @($pub.files).Count, $pub.version, (ConvertTo-IsoText $pub.publishedUtc), $pub.publishedBy) }
    else {
        $groups = $diff | Group-Object change | ForEach-Object { '{0}: {1}' -f $_.Name, (Format-List5 @($_.Group | ForEach-Object { $_.path })) }
        Add-Result 'code' 'Fail' ("{0} file(s) differ from what was published. {1}. Republish, or find out who changed them." -f $diff.Count, ($groups -join '; '))
    }
    $repoVer = Get-DevVersion
    if ([string]$pub.version -ne $repoVer) { Add-Result 'code' 'Warn' "Share runs v$($pub.version); the repo is v$repoVer." }
}

# ---- config
$cfg = $null
try {
    $cfg = Get-SchedulerConfig -ShareRoot $ShareRoot
    if ($null -ne $pub -and [string]$pub.variant -ne $cfg.Variant) { Add-Result 'config' 'Fail' "Config says '$($cfg.Variant)' but '$($pub.variant)' was published." }
    else { Add-Result 'config' 'OK' "Variant $($cfg.Variant)." }
} catch { Add-Result 'config' 'Fail' $_.Exception.Message }
if ($null -eq $cfg) { $results | Format-Table -AutoSize -Wrap; exit 2 }
$p = $cfg.Paths

# ---- schedule
$sch = $null
try {
    $sch = Get-Schedule -Config $cfg
    $units = @($sch.Sessions | ForEach-Object { [string](Get-Prop $_ 'unitKey' $_.sessionKey) } | Sort-Object -Unique).Count
    Add-Result 'schedule' 'OK' ("{0} sessions ({1} classes), generated {2}." -f @($sch.Sessions).Count, $units, $sch.GeneratedUtc)
} catch { Add-Result 'schedule' 'Fail' $_.Exception.Message }

# ---- ledger
$bad = 0
$ledger = @()
if (Test-Path -LiteralPath $p.Ledger) {
    $ledger = Read-Ledger -Path $p.Ledger -BadLines ([ref]$bad)
    $fi = Get-Item -LiteralPath $p.Ledger -Force
    $torn = $false
    if ($fi.Length -gt 0) {
        $fs = [IO.File]::Open($p.Ledger, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
        try { [void]$fs.Seek(-1, [IO.SeekOrigin]::End); $torn = ($fs.ReadByte() -ne 10) } finally { $fs.Dispose() }
    }
    $status = 'OK'; $notes = @()
    if ($bad -gt 0) { $status = 'Warn'; $notes += "$bad unreadable line(s) (ignored by every reader; look for hand edits)" }
    if ($torn) { $status = 'Warn'; $notes += 'last line is incomplete (a write was cut off; the next writer repairs it)' }
    if ($null -ne $sch) {
        $known = @{}; foreach ($s in $sch.Sessions) { $known[[string]$s.sessionKey] = $true }
        $orphans = @($ledger | Where-Object { -not $known.ContainsKey([string]$_.sessionKey) } | ForEach-Object { [string]$_.sessionKey } | Sort-Object -Unique)
        if ($orphans.Count -gt 0) { $status = 'Warn'; $notes += ("rows for {0} session(s) no longer on the schedule: {1}" -f $orphans.Count, (Format-List5 $orphans)) }
    }
    $detail = "{0} rows, {1:N1} KB." -f @($ledger).Count, ($fi.Length / 1KB)
    if ($notes.Count) { $detail += ' ' + ($notes -join '; ') + '.' }
    Add-Result 'ledger' $status $detail
} else { Add-Result 'ledger' 'OK' 'No registrations yet.' }

# ---- seats
if ($null -ne $sch) {
    $tracker = Get-RegistrationState -Sessions $sch.Sessions -Ledger $ledger
    $fresh = Get-SeatSummary -Sessions $sch.Sessions -Tracker $tracker
    $snap = Read-JsonFile -Path $p.Snapshot
    $problem = $null
    if ($null -eq $snap) { $problem = 'No published snapshot (pages show no seats).' }
    else {
        $pubBy = @{}; foreach ($s in @($snap.sessions)) { $pubBy[[string]$s.sessionKey] = $s }
        $wrong = @($fresh | Where-Object {
                $o = $pubBy[$_.sessionKey]
                $null -eq $o -or [int]$o.seatsTaken -ne $_.seatsTaken -or [int]$o.seatsWaitlisted -ne $_.seatsWaitlisted -or [int]$o.seatsAvailable -ne $_.seatsAvailable
            } | ForEach-Object { $_.sessionKey })
        if ($wrong.Count -gt 0) { $problem = "Snapshot differs from a fresh recount for $($wrong.Count) session(s): $(Format-List5 $wrong)." }
        elseif ((ConvertTo-IsoText (Get-Prop $snap 'scheduleGeneratedUtc' '')) -ne [string]$sch.GeneratedUtc) { $problem = 'Snapshot was made from an older schedule.' }
    }
    $active = $tracker.Active.Count
    $waiting = @($fresh | Where-Object { $_.seatsWaitlisted -gt 0 } | ForEach-Object { $_.unitKey } | Sort-Object -Unique).Count
    if ($null -eq $problem) { Add-Result 'seats' 'OK' ("Snapshot matches a fresh recount. {0} active registrations; {1} class(es) have a waitlist." -f $active, $waiting) }
    elseif ($Fix) {
        try { [void](Invoke-VariantRepublish -Config $cfg); Add-Result 'seats' 'OK' "$problem Fixed: republished." }
        catch { Add-Result 'seats' 'Fail' "$problem Republish failed: $($_.Exception.Message)" }
    } else { Add-Result 'seats' 'Warn' "$problem Run with -Fix (or admin\Publish-Snapshot.ps1)." }
}

# ---- locks
$stale = [int]$cfg.Settings.softLock.staleSeconds
if ($cfg.Variant -eq 'optionAC_inboxIngest') { $stale = [int]$cfg.Settings.ingest.staleSeconds }
$lockFiles = @(Get-ChildItem -LiteralPath $p.Locks -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne '.gitkeep' })
$old = New-Object System.Collections.ArrayList; $busy = 0
foreach ($f in $lockFiles) {
    $age = Get-LockAgeSeconds -Path $f.FullName -Dir $p.Locks
    $limit = $stale; if ($f.Name -like '.clock_*' -or $f.Name -like '.init_*') { $limit = 60 }
    if ($age -gt $limit) { [void]$old.Add([pscustomobject]@{ File = $f; Age = $age }) } elseif ($age -ge 0) { $busy++ }
}
if ($old.Count -eq 0) { Add-Result 'locks' 'OK' ("{0} lock/ticket file(s) in use right now." -f $busy) }
else {
    $names = Format-List5 @($old | ForEach-Object { '{0} ({1:N0} s)' -f $_.File.Name, $_.Age })
    if ($Fix) {
        foreach ($o in $old) { Remove-Item -LiteralPath $o.File.FullName -Force -ErrorAction SilentlyContinue }
        Add-Result 'locks' 'OK' "Removed $($old.Count) stale file(s): $names."
    } else { Add-Result 'locks' 'Warn' "$($old.Count) stale file(s), left by a PC that crashed or lost the network (writers also clear these): $names." }
}

# ---- inbox (option A/C)
if ($cfg.Variant -eq 'optionAC_inboxIngest') {
    $now = [DateTime]::UtcNow
    $waitingFiles = @(Get-ChildItem -LiteralPath $p.Inbox -Filter '*.json' -File -ErrorAction SilentlyContinue)
    $parts = @(Get-ChildItem -LiteralPath $p.Inbox -Filter '*.part' -File -ErrorAction SilentlyContinue | Where-Object { ($now - $_.LastWriteTimeUtc).TotalMinutes -gt 10 })
    $limit = [Math]::Max(120, 2 * [int]$cfg.Settings.ingest.intervalSeconds)
    $oldest = 0; if ($waitingFiles.Count) { $oldest = ($now - ($waitingFiles | Sort-Object LastWriteTimeUtc | Select-Object -First 1).LastWriteTimeUtc).TotalSeconds }
    $msg = "{0} request(s) waiting (oldest {1:N0} s); {2} abandoned .part file(s)." -f $waitingFiles.Count, $oldest, $parts.Count
    if ($oldest -le $limit -and $parts.Count -eq 0) { Add-Result 'inbox' 'OK' $msg }
    elseif ($Fix) {
        foreach ($x in $parts) { Remove-Item -LiteralPath $x.FullName -Force -ErrorAction SilentlyContinue }
        try {
            $run = Invoke-InboxIngest -Config $cfg -LockTimeoutSeconds 30 -Trigger 'health-fix'
            Add-Result 'inbox' 'OK' ("$msg Fixed: ingested {0} file(s), removed {1} .part file(s)." -f $run.Files, $parts.Count)
        } catch { Add-Result 'inbox' 'Fail' "$msg Ingest failed: $($_.Exception.Message)" }
    } else { Add-Result 'inbox' 'Warn' "$msg Requests should not wait longer than $limit s: is anyone ingesting? Run with -Fix or Start-IngestLoop.ps1." }
}

# ---- activity (logs)
$cutoff = [DateTime]::UtcNow.AddHours(-$LogHours)
$logFiles = @(Get-ChildItem -LiteralPath $p.Logs -Filter '*.log' -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTimeUtc -ge $cutoff })
$codes = @{}; $errors = New-Object System.Collections.ArrayList; $machines = @{}
foreach ($lf in $logFiles) {
    foreach ($line in [IO.File]::ReadAllLines($lf.FullName)) {
        $ts = [datetime]::MinValue
        $first = ($line -split ' ', 2)[0]
        if (-not [datetime]::TryParse($first, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$ts)) { continue }
        if ($ts -lt $cutoff) { continue }
        $machines[($lf.BaseName -replace '_\d{8}$', '')] = $true
        if ($line -match '\] (Register|Cancel) \S+ .*-> (\d{3})') { $codes[$Matches[2]] = 1 + [int]$codes[$Matches[2]] }
        if ($line -match '(?i)error|exception|failed|denied|lock lost|over maxHoldSeconds|could not|cannot') { [void]$errors.Add($line) }
    }
}
$submits = 0; foreach ($k in $codes.Keys) { $submits += $codes[$k] }
$codeText = (@($codes.Keys | Sort-Object | ForEach-Object { "$_ x$($codes[$_])" }) -join ', ')
if (-not $codeText) { $codeText = 'none' }
$detail = "Last $LogHours h: $submits submit/cancel request(s) ($codeText); log entries from $($machines.Count) PC(s)."
if ($errors.Count -gt 0) {
    $detail += " $($errors.Count) error line(s); latest: " + (($errors | Select-Object -Last 3) -join ' || ')
    Add-Result 'activity' 'Warn' $detail
} else { Add-Result 'activity' 'OK' $detail }

# ---- report
$worst = 0
foreach ($r in $results) { if ($r.Status -eq 'Fail') { $worst = 2 } elseif ($r.Status -eq 'Warn' -and $worst -lt 1) { $worst = 1 } }
$report = [pscustomobject][ordered]@{ shareRoot = $ShareRoot; variant = $cfg.Variant; checkedUtc = [DateTime]::UtcNow.ToString('o'); fixed = [bool]$Fix; status = @('OK', 'Warn', 'Fail')[$worst]; results = @($results.ToArray()) }
if ($OutFile) { Write-JsonAtomic -Path $OutFile -Object $report -Depth 5 }
if ($PassThru) { $report }
else {
    $results | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Host
    Write-Host ("Overall: {0}" -f $report.status)
}
exit $worst

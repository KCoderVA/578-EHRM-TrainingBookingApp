# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: load-tests a TEST copy of the share from one or more PCs at once, then verifies nothing was
  overbooked, lost or doubled. Never point it at the live share.
.DESCRIPTION
  Modes:
    Prepare  Writes a synthetic schedule to the test share (one single-day class and one two-day class, each with
             -Seats seats, open to the role "Stress Tester") and republishes the seats. Refuses if the ledger has
             rows that are not stress-test rows.
    Run      Starts -Processes separate PowerShell processes on this PC. Each loads the TEST share's own code (as a
             user's watcher would), waits for -StartAtUtc, then sends -SubmitsPerProcess registrations through the
             variant's real write path. Results go to <share>\logs\stress\<RunId>\<machine>_<n>.json.
             Run it on several PCs with the same -RunId and -StartAtUtc to reproduce many people pressing Submit
             at the same moment across the facility network.
    Verify   Reads every result file of -RunId plus the ledger and checks the invariants (below), and prints
             timing (median, 95th percentile, max) per PC.
    Reset    Archives the test ledger, inbox/status/processed files and stress results, then republishes empty seats.
  Invariants checked by Verify:
    1. every request was answered (200, or 503 "busy" which the page asks the user to retry; reported separately)
    2. per class, confirmed answers never exceed the seats; the recount agrees with the answers
    3. the ledger has exactly one Register row per class day for each Registered answer, and no others
    4. the published snapshot equals a fresh recount
    5. no lock or ticket files are left behind
.EXAMPLE
  .\Invoke-ShareStressTest.ps1 -ShareRoot '\\server\share\Informatics\EHRMScheduler_TEST' -Mode Prepare -Seats 15
  # on each of 3 PCs, at the same time:
  .\Invoke-ShareStressTest.ps1 -ShareRoot '\\server\...\EHRMScheduler_TEST' -Mode Run -RunId pilot1 -Processes 10 -StartAtUtc '2027-01-12T15:00:00Z'
  .\Invoke-ShareStressTest.ps1 -ShareRoot '\\server\...\EHRMScheduler_TEST' -Mode Verify -RunId pilot1
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible. The share folder name must contain "test" (or pass -Force).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ShareRoot,
    [ValidateSet('Prepare', 'Run', 'Verify', 'Reset')][string]$Mode = 'Run',
    [string]$RunId = 'stress',
    [int]$Processes = 8,
    [int]$SubmitsPerProcess = 2,
    [int]$Seats = 12,
    [string]$StartAtUtc,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../common/DevCommon.ps1')
$ShareRoot = Resolve-DevShareRoot -ShareRoot $ShareRoot -MustExist
if (-not $Force -and (Split-Path -Leaf $ShareRoot) -notmatch '(?i)test') { throw "Refusing: '$ShareRoot' does not look like a test share (name must contain 'test'). Use -Force only for a disposable copy." }
if ($RunId -notmatch '^[A-Za-z0-9_-]{1,40}$') { throw 'RunId may only contain letters, digits, - and _.' }
$variant = Resolve-DevVariant -ShareRoot $ShareRoot
$srcLib = Join-Path (Get-VariantSourceRoot -Variant $variant) 'lib'
. (Join-Path $srcLib 'SchedulerCommon.ps1')
. (Join-Path $srcLib 'VariantWriter.ps1')
$cfg = Get-SchedulerConfig -ShareRoot $ShareRoot
$p = $cfg.Paths
$role = 'Stress Tester'
$resultDir = Join-Path $p.Logs "stress/$RunId"

function Test-OnlyStressRows {
    if (-not (Test-Path -LiteralPath $p.Ledger)) { return $true }
    $rows = Read-Ledger -Path $p.Ledger
    return (@($rows | Where-Object { [string]$_.email -notlike 'stress.*@test.invalid' }).Count -eq 0)
}

switch ($Mode) {
    'Prepare' {
        if (-not (Test-OnlyStressRows)) { throw 'The ledger has real registrations. Use an empty test share.' }
        $day = (Get-Date).AddDays(30).ToString('yyyy-MM-dd'); $day2 = (Get-Date).AddDays(31).ToString('yyyy-MM-dd')
        $mk = { param($k, $u, $d, $n, $dd) [pscustomobject][ordered]@{ sessionKey = $k; unitKey = $u; className = 'Stress test'; scenario = 'Stress test'; day = $n; days = $dd
                date = $d; start = '08:00'; end = '09:00'; startText = '8:00 AM'; endText = '9:00 AM'; location = 'Test room'; isVirtual = $false; teamsLink = ''
                seatsMax = $Seats; seatsHeld = 0; active = $true; eligibleRoles = @($role) } }
        $k1 = "$day 08:00 | Test room | Stress single"; $k2 = "$day 08:00 | Test room | Stress two-day"; $k3 = "$day2 08:00 | Test room | Stress two-day"
        $sch = [pscustomobject][ordered]@{ schemaVersion = 2; generatedUtc = [DateTime]::UtcNow.ToString('o'); source = [pscustomobject]@{ page = 'Invoke-ShareStressTest' }
            sessions = @((& $mk $k1 $k1 $day 1 1), (& $mk $k2 $k2 $day 1 2), (& $mk $k3 $k2 $day2 2 2)) }
        Write-JsonAtomic -Path $p.Schedule -Object $sch -Depth 6
        [void](Invoke-VariantRepublish -Config $cfg)
        Write-Host "Prepared $ShareRoot ($variant): 2 classes x $Seats seats for role '$role'."
    }
    'Run' {
        New-Item -ItemType Directory -Path $resultDir -Force | Out-Null
        $start = [DateTime]::UtcNow.AddSeconds(15)
        if ($StartAtUtc) { $start = [DateTime]::Parse($StartAtUtc, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AdjustToUniversal) }
        $sch = Read-JsonFile -Path $p.Schedule
        $units = @($sch.sessions | Where-Object { $_.sessionKey -eq $_.unitKey } | ForEach-Object { [string]$_.sessionKey })
        $worker = {
            param($Share, $N, $StartTicks, $Count, $Units, $Role, $OutFile)
            $ErrorActionPreference = 'Stop'
            . (Join-Path $Share 'lib/SchedulerCommon.ps1'); . (Join-Path $Share 'lib/VariantWriter.ps1')
            $cfg = Get-SchedulerConfig -ShareRoot $Share
            $cache = New-LedgerCache
            Invoke-SchedulerWarmup -Config $cfg -Cache $cache
            $wait = ([datetime]$StartTicks - [DateTime]::UtcNow).TotalMilliseconds
            if ($wait -gt 0) { Start-Sleep -Milliseconds ([int]$wait) }
            $rand = New-Object Random ($N * 7919 + [Environment]::TickCount)
            $out = New-Object System.Collections.ArrayList
            for ($i = 1; $i -le $Count; $i++) {
                $unit = $Units[$rand.Next(0, $Units.Count)]
                $sub = [pscustomobject]@{ submissionId = [guid]::NewGuid().ToString('N'); submittedUtc = [DateTime]::UtcNow.ToString('o'); action = 'Register'
                    email = ('stress.{0}.{1}.{2}@test.invalid' -f [Environment]::MachineName, $N, $i).ToLowerInvariant(); name = "Stress $N $i"; role = $Role
                    sessionKeys = @($unit); userName = 'stress'; machine = [Environment]::MachineName }
                $t0 = [DateTime]::UtcNow
                $r = Invoke-VariantSubmit -Config $cfg -Submission $sub -Cache $cache
                $deadline = [DateTime]::UtcNow.AddSeconds(120)
                while ($r.Code -eq 202 -and [DateTime]::UtcNow -lt $deadline) {
                    Start-Sleep -Milliseconds 500
                    $st = Get-VariantStatus -Config $cfg -SubmissionId $sub.submissionId -Cache $cache
                    if ($st.state -eq 'Done') { $r = @{ Code = 200; Body = $st } }
                }
                $res = @(); if ($r.Body.PSObject.Properties['results']) { $res = @($r.Body.results) }
                $timing = $null; if ($r.Body.PSObject.Properties['timing']) { $timing = $r.Body.timing }
                [void]$out.Add([pscustomobject][ordered]@{ machine = [Environment]::MachineName; worker = $N; unit = $unit; email = $sub.email; submissionId = $sub.submissionId
                        code = $r.Code; state = [string]$r.Body.state; outcome = [string](@($res | ForEach-Object { $_.outcome }) -join ',')
                        status = [string](@($res | ForEach-Object { $_.status }) -join ','); totalMs = [int]([DateTime]::UtcNow - $t0).TotalMilliseconds
                        waitedMs = $(if ($timing) { [int]$timing.waitedMs } else { $null }); heldMs = $(if ($timing) { [int]$timing.heldMs } else { $null }) })
            }
            Write-JsonAtomic -Path $OutFile -Object @($out.ToArray()) -Depth 4
        }
        Write-Host ("Starting {0} process(es) on {1}; first submit at {2:HH:mm:ss} UTC." -f $Processes, [Environment]::MachineName, $start)
        $jobs = @(1..$Processes | ForEach-Object {
                $file = Join-Path $resultDir ('{0}_{1}.json' -f [Environment]::MachineName, $_)
                Start-Job -ScriptBlock $worker -ArgumentList $ShareRoot, $_, $start.Ticks, $SubmitsPerProcess, $units, $role, $file
            })
        [void]($jobs | Wait-Job -Timeout (600 + [Math]::Max(0, ($start - [DateTime]::UtcNow).TotalSeconds)))
        foreach ($j in $jobs) { if ($j.State -ne 'Completed') { Write-Warning "Job $($j.Id): $($j.State) $(($j.ChildJobs[0].JobStateInfo.Reason | Out-String).Trim())" } }
        $jobs | Receive-Job -ErrorAction Continue | Out-Null
        $jobs | Remove-Job -Force
        Write-Host "Done. Run -Mode Verify -RunId $RunId after every PC has finished."
    }
    'Verify' {
        $results = New-Object System.Collections.ArrayList
        foreach ($f in @(Get-ChildItem -LiteralPath $resultDir -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
            $x = Read-JsonFile -Path $f.FullName
            foreach ($r in @($x)) { [void]$results.Add($r) }
        }
        if ($results.Count -eq 0) { throw "No results in $resultDir." }
        $sch = Get-Schedule -Config $cfg
        $ledger = @(); if (Test-Path -LiteralPath $p.Ledger) { $ledger = Read-Ledger -Path $p.Ledger }
        $tracker = Get-RegistrationState -Sessions $sch.Sessions -Ledger $ledger
        $fresh = Get-SeatSummary -Sessions $sch.Sessions -Tracker $tracker
        $snap = Read-JsonFile -Path $p.Snapshot
        $fails = New-Object System.Collections.ArrayList
        $ok = @($results | Where-Object { $_.code -eq 200 }); $busy = @($results | Where-Object { $_.code -eq 503 })
        $other = @($results | Where-Object { $_.code -ne 200 -and $_.code -ne 503 })
        if ($other.Count) { [void]$fails.Add("1. $($other.Count) request(s) got neither 200 nor 503: $(@($other | ForEach-Object { $_.code } | Sort-Object -Unique) -join ',')") }
        foreach ($u in @($tracker.Index.Cap.Keys)) {
            $cap = [int]$tracker.Index.Cap[$u]
            $conf = @($ok | Where-Object { $_.unit -eq $u -and $_.status -eq 'Confirmed' }).Count
            $standing = Get-UnitStanding -Tracker $tracker -Unit $u
            $nowConf = @($standing | Where-Object { $_.status -eq 'Confirmed' }).Count
            if ($conf -gt $cap) { [void]$fails.Add("2. $u answered Confirmed $conf times for $cap seats") }
            if ($nowConf -ne [Math]::Min($cap, @($standing).Count)) { [void]$fails.Add("2. $u recount has $nowConf confirmed for $(@($standing).Count) people and $cap seats") }
            $want = @($ok | Where-Object { $_.unit -eq $u -and $_.outcome -eq 'Registered' }).Count * $tracker.Index.Members[$u].Count
            $have = @($ledger | Where-Object { $tracker.Index.UnitOf[[string]$_.sessionKey] -eq $u -and $_.action -eq 'Register' }).Count
            if ($want -ne $have) { [void]$fails.Add("3. $u ledger has $have Register rows; answers imply $want") }
        }
        if ($null -eq $snap) { [void]$fails.Add('4. no snapshot') }
        else {
            foreach ($f in $fresh) {
                $o = @($snap.sessions | Where-Object { $_.sessionKey -eq $f.sessionKey })
                if ($o.Count -ne 1 -or [int]$o[0].seatsTaken -ne $f.seatsTaken -or [int]$o[0].seatsWaitlisted -ne $f.seatsWaitlisted) { [void]$fails.Add("4. snapshot differs for $($f.sessionKey)") }
            }
        }
        $left = @(Get-ChildItem -LiteralPath $p.Locks -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne '.gitkeep' })
        if ($left.Count) { [void]$fails.Add("5. $($left.Count) lock/ticket file(s) left: $(@($left | Select-Object -First 5 | ForEach-Object { $_.Name }) -join ', ')") }

        Write-Host ("{0} request(s) from {1} PC(s): {2} answered, {3} busy (retry), {4} other." -f $results.Count, @($results | ForEach-Object { $_.machine } | Sort-Object -Unique).Count, $ok.Count, $busy.Count, $other.Count)
        $results | Group-Object machine | ForEach-Object {
            $t = @($_.Group | ForEach-Object { [int]$_.totalMs } | Sort-Object)
            $h = @($_.Group | Where-Object { $null -ne $_.heldMs } | ForEach-Object { [int]$_.heldMs })
            $p95 = $t[[Math]::Min($t.Count - 1, [int][Math]::Ceiling(0.95 * $t.Count) - 1)]
            $held = ''; if ($h.Count) { $held = ', lock held avg {0} ms max {1} ms' -f [int](($h | Measure-Object -Average).Average), ($h | Measure-Object -Maximum).Maximum }
            Write-Host ('  {0}: {1} requests, answer time median {2} ms, p95 {3} ms, max {4} ms{5}' -f $_.Name, $t.Count, $t[[int][Math]::Floor(($t.Count - 1) / 2)], $p95, $t[-1], $held)
        }
        if ($fails.Count) { $fails | ForEach-Object { Write-Host "FAIL $_" -ForegroundColor Red }; exit 1 }
        Write-Host 'PASS: all invariants hold.' -ForegroundColor Green
        exit 0
    }
    'Reset' {
        if (-not (Test-OnlyStressRows)) { throw 'The ledger has real registrations. Refusing to reset.' }
        $bucket = Join-Path $p.Archive ('stressReset_' + (Get-Date).ToString('yyyyMMdd-HHmmss'))
        New-Item -ItemType Directory -Path $bucket -Force | Out-Null
        if (Test-Path -LiteralPath $p.Ledger) { Move-Item -LiteralPath $p.Ledger -Destination $bucket }
        foreach ($d in @($p.Inbox, $p.Status, $p.Processed, (Join-Path $p.Logs 'stress'))) {
            if (Test-Path -LiteralPath $d) {
                $dest = Join-Path $bucket (Split-Path -Leaf $d)
                New-Item -ItemType Directory -Path $dest -Force | Out-Null
                Get-ChildItem -LiteralPath $d -Force | Where-Object { $_.Name -ne '.gitkeep' } | Move-Item -Destination $dest
            }
        }
        [void](Invoke-VariantRepublish -Config $cfg)
        Write-Host "Reset $ShareRoot. Previous test data: $bucket"
    }
}

# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Dependency-free test suite (no Pester needed: Windows PowerShell 5.1 ships Pester 3.4, which cannot run
  Pester 5 tests, and VA machines usually cannot install modules).
.DESCRIPTION
  Sections: shared-file identity across variants, seat model, ledger I/O, JSON, locks, schedule seeding,
  end-to-end concurrency for both variants (separate processes), and the watcher's HTTP API.
  Everything runs in a temporary folder that is deleted afterwards.
.EXAMPLE
  .\tests\Invoke-SelfTests.ps1               # everything
  .\tests\Invoke-SelfTests.ps1 -Quick        # skip the multi-process and HTTP sections
  .\tests\Invoke-SelfTests.ps1 -Concurrency 40
.NOTES
  Version 0.3.0. Exit code 1 when any test fails.
#>
[CmdletBinding()]
param([switch]$Quick, [int]$Concurrency = 24, [string]$WorkDir)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$variants = 'optionB_softLock', 'optionAC_inboxIngest'
$shareOf = @{}; foreach ($v in $variants) { $shareOf[$v] = Join-Path $root "src/variants/$v/share" }
. (Join-Path $shareOf['optionB_softLock'] 'lib/SchedulerCommon.ps1')

if (-not $WorkDir) { $WorkDir = Join-Path ([IO.Path]::GetTempPath()) ('schedTests_' + [guid]::NewGuid().ToString('N').Substring(0, 8)) }
New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null
$exe = (Get-Process -Id $PID).Path

$script:pass = 0; $script:fail = 0; $script:failures = New-Object System.Collections.ArrayList
function Test-Case([string]$Name, [scriptblock]$Body) {
    try { & $Body; $script:pass++; Write-Host "  [pass] $Name" -ForegroundColor Green }
    catch { $script:fail++; [void]$script:failures.Add("$Name : $($_.Exception.Message)"); Write-Host "  [FAIL] $Name : $($_.Exception.Message)" -ForegroundColor Red }
}
function Assert-Equal($Expected, $Actual, [string]$What = 'value') { if ($Expected -ne $Actual) { throw "$What expected '$Expected' but was '$Actual'" } }
function Assert-True($Condition, [string]$What) { if (-not $Condition) { throw "expected: $What" } }
function Section([string]$Name) { Write-Host "`n== $Name" -ForegroundColor Cyan }

# ---------------------------------------------------------------- fixtures
function New-Sess([string]$Key, [int]$Max, [string]$Unit = '', [string]$Date = '2099-01-05', [string]$Start = '08:00', [string[]]$Roles = @(), [int]$Held = 0, [bool]$Active = $true) {
    if (-not $Unit) { $Unit = $Key }
    [pscustomobject]@{ sessionKey = $Key; unitKey = $Unit; seatsMax = $Max; seatsHeld = $Held; active = $Active; date = $Date; start = $Start; eligibleRoles = $Roles; teamsLink = '' }
}
function New-Sub([string]$Id, [string]$Email, [string[]]$Keys, [string]$Action = 'Register', [string]$Role = 'Nurse', [string]$Utc = '') {
    if (-not $Utc) { $Utc = '2026-12-16T10:00:00.0000000Z' }
    [pscustomobject]@{ submissionId = $Id; submittedUtc = $Utc; action = $Action; email = $Email; name = $Email; role = $Role; sessionKeys = $Keys; userName = 'u'; machine = 'm' }
}
$fixture = @(
    (New-Sess 'A' 2),
    (New-Sess 'B' 3 -Held 1),
    (New-Sess 'M1' 2 -Unit 'M1'),
    (New-Sess 'M2' 1 -Unit 'M1' -Date '2099-01-06'),
    (New-Sess 'R' 5 -Roles @('Pharmacist')),
    (New-Sess 'X' 5 -Active $false),
    (New-Sess 'P' 5 -Date '2000-01-01')
)
function Resolve-Simple($Ledger, $Subs) { Resolve-Submissions -Sessions $fixture -Ledger $Ledger -Submissions $Subs -Now ([datetime]'2026-12-16') }
function Outcomes($r) { @($r.Results | ForEach-Object { $_.results } | ForEach-Object { "$($_.sessionKey):$($_.outcome):$($_.status)" }) -join ',' }

Section 'Shared files are identical in every variant'
foreach ($rel in 'lib/SchedulerCommon.ps1', 'watcher/Start-SchedulerWatcher.ps1', 'launcher/Launch-Scheduler.ps1', 'launcher/Launch-EHRM-Scheduler.bat', 'admin/Publish-Snapshot.ps1', 'web/schedulerBridge.js', 'web/index.html', 'web/help.html') {
    Test-Case "identical: $rel" {
        $h = @($variants | ForEach-Object { (Get-FileHash -LiteralPath (Join-Path $shareOf[$_] $rel) -Algorithm SHA256).Hash } | Select-Object -Unique)
        Assert-Equal 1 $h.Count 'distinct hashes'
    }
}
Test-Case 'each variant defines the writer contract' {
    foreach ($v in $variants) {
        $t = [IO.File]::ReadAllText((Join-Path $shareOf[$v] 'lib/VariantWriter.ps1'))
        foreach ($fn in 'Invoke-VariantSubmit', 'Get-VariantStatus', 'Invoke-VariantRepublish') { Assert-True ($t -match "function $fn\b") "$v defines $fn" }
    }
}
Test-Case 'page loads the bridge before its own script' {
    $html = [IO.File]::ReadAllText((Join-Path $shareOf['optionB_softLock'] 'web/index.html'))
    $i = $html.IndexOf('<script src="schedulerBridge.js"></script>'); $j = $html.IndexOf("'use strict';")
    Assert-True ($i -gt 0 -and $i -lt $j) 'bridge tag before the main script'
}

Section 'Seat model'
Test-Case 'confirms up to capacity in order, then waitlists with positions' {
    $r = Resolve-Simple @() @((New-Sub 's3' 'c@x.gov' @('A') -Utc '2026-12-16T10:00:03Z'), (New-Sub 's1' 'a@x.gov' @('A') -Utc '2026-12-16T10:00:01Z'), (New-Sub 's2' 'b@x.gov' @('A') -Utc '2026-12-16T10:00:02Z'))
    $by = @{}; foreach ($x in $r.Results) { $by[$x.submissionId] = $x.results[0] }
    Assert-Equal 'Confirmed' $by['s1'].status 's1'; Assert-Equal 'Confirmed' $by['s2'].status 's2'
    Assert-Equal 'Waitlisted' $by['s3'].status 's3'; Assert-Equal 1 $by['s3'].position 's3 position'
    Assert-Equal 3 $r.Rows.Count 'ledger rows'
}
Test-Case 'held seats reduce capacity' {
    $r = Resolve-Simple @() @((New-Sub 'a' 'a@x.gov' @('B')), (New-Sub 'b' 'b@x.gov' @('B')), (New-Sub 'c' 'c@x.gov' @('B')))
    $s = Get-SeatSummary -Sessions $fixture -Ledger $r.Rows
    $b = $s | Where-Object { $_.sessionKey -eq 'B' }
    Assert-Equal 2 $b.seatsTaken 'taken'; Assert-Equal 1 $b.seatsWaitlisted 'waitlisted'; Assert-Equal 0 $b.seatsAvailable 'available'; Assert-Equal 'Full' $b.status 'status'
}
Test-Case 'cancel frees the seat and promotes the first waitlisted person' {
    $r1 = Resolve-Simple @() @((New-Sub 'a' 'a@x.gov' @('A')), (New-Sub 'b' 'b@x.gov' @('A')), (New-Sub 'c' 'c@x.gov' @('A')))
    $r2 = Resolve-Simple $r1.Rows @((New-Sub 'x' 'A@X.GOV' @('A') -Action 'Cancel'))
    Assert-Equal 'A:Cancelled:' (Outcomes $r2) 'cancel outcome'
    $mine = Get-UserRegistrations -Sessions $fixture -Ledger (@($r1.Rows) + @($r2.Rows)) -Email 'c@x.gov'
    Assert-Equal 'Confirmed' $mine[0].status 'promoted'
}
Test-Case 're-registering after cancelling goes to the back of the line' {
    $r1 = Resolve-Simple @() @((New-Sub 'a' 'a@x.gov' @('A') -Utc '1'), (New-Sub 'b' 'b@x.gov' @('A') -Utc '2'), (New-Sub 'c' 'c@x.gov' @('A') -Utc '3'))
    $r2 = Resolve-Simple $r1.Rows @((New-Sub 'x' 'a@x.gov' @('A') -Action 'Cancel' -Utc '4'), (New-Sub 'y' 'a@x.gov' @('A') -Utc '5'))
    $r = $r2.Results | Where-Object { $_.submissionId -eq 'y' }
    Assert-Equal 'Waitlisted' $r.results[0].status 'a after re-registering'
}
Test-Case 'multi-day class: one decision for every day, capacity is the smallest day' {
    $r = Resolve-Simple @() @((New-Sub 'a' 'a@x.gov' @('M1', 'M2') -Utc '1'), (New-Sub 'b' 'b@x.gov' @('M2') -Utc '2'))
    Assert-Equal 'M1:Registered:Confirmed,M2:Registered:Confirmed,M2:Registered:Waitlisted' (Outcomes $r) 'outcomes'
    Assert-Equal 4 $r.Rows.Count 'a row for every day of both registrations'
    $s = Get-SeatSummary -Sessions $fixture -Ledger $r.Rows
    Assert-Equal 1 ($s | Where-Object { $_.sessionKey -eq 'M1' }).seatsTaken 'M1 taken'
    Assert-Equal 0 ($s | Where-Object { $_.sessionKey -eq 'M1' }).seatsAvailable 'M1 available (unit capacity 1)'
}
Test-Case 'duplicate, unknown, closed, past and wrong-role requests' {
    $r1 = Resolve-Simple @() @((New-Sub 'a' 'a@x.gov' @('A')))
    $r = Resolve-Simple $r1.Rows @((New-Sub 'b' 'a@x.gov' @('A', 'nope', 'X', 'P', 'R')))
    Assert-Equal 'A:AlreadyRegistered:Confirmed,nope:Rejected:,X:Rejected:,P:Rejected:,R:Rejected:' (Outcomes $r) 'outcomes'
    Assert-Equal 0 $r.Rows.Count 'no rows'
    $ok = Resolve-Simple @() @((New-Sub 'c' 'c@x.gov' @('R') -Role 'Pharmacist'))
    Assert-Equal 'R:Registered:Confirmed' (Outcomes $ok) 'eligible role'
}
Test-Case 'cancelling a class you are not in' {
    Assert-Equal 'A:NotRegistered:' (Outcomes (Resolve-Simple @() @((New-Sub 'a' 'a@x.gov' @('A') -Action 'Cancel')))) 'outcome'
}
Test-Case 'same input gives the same output (fixed order)' {
    $subs = @(1..6 | ForEach-Object { New-Sub "s$_" "u$_@x.gov" @('A') -Utc ('2026-12-16T10:00:0{0}Z' -f (7 - $_)) })
    $o1 = Outcomes (Resolve-Simple @() $subs); $o2 = Outcomes (Resolve-Simple @() @($subs | Sort-Object { Get-Random }))
    Assert-Equal $o1 $o2 'outcomes'
}
Test-Case 'seat numbers rebuild from the ledger alone' {
    $r = Resolve-Simple @() @(1..5 | ForEach-Object { New-Sub "s$_" "u$_@x.gov" @('A', 'B') -Utc "$_" })
    $s = Get-SeatSummary -Sessions $fixture -Ledger $r.Rows
    Assert-Equal 2 ($s | Where-Object { $_.sessionKey -eq 'A' }).seatsTaken 'A'; Assert-Equal 3 ($s | Where-Object { $_.sessionKey -eq 'A' }).seatsWaitlisted 'A wait'
}

Section 'Ledger, JSON and lock files'
$io = Join-Path $WorkDir 'io'; New-Item -ItemType Directory -Path $io -Force | Out-Null
Test-Case 'append repairs a torn last line and the cache reads only new rows' {
    $p = Join-Path $io 'ledger.ndjson'
    Add-LedgerLines -Path $p -Lines @('{"a":1}', '{"a":2}')
    [IO.File]::AppendAllText($p, '{"a":3, "torn')
    $c = New-LedgerCache
    [void](Update-LedgerCache -Cache $c -Path $p); Assert-Equal 2 $c.Rows.Count 'rows before repair (partial line held back)'
    Add-LedgerLines -Path $p -Lines @('{"a":4}')
    [void](Update-LedgerCache -Cache $c -Path $p)
    Assert-Equal 3 $c.Rows.Count 'rows after repair'; Assert-Equal 1 $c.BadLines 'torn line counted as bad'
    Assert-Equal 4 $c.Rows[2].a 'new row parsed'
}
Test-Case 'cache rebuilds when the file is replaced (restore from backup)' {
    $p = Join-Path $io 'ledger2.ndjson'
    Add-LedgerLines -Path $p -Lines @('{"a":1}', '{"a":2}', '{"a":3}')
    $c = New-LedgerCache; [void](Update-LedgerCache -Cache $c -Path $p)
    [IO.File]::WriteAllText($p, "{`"b`":9}`n{`"b`":8}`n{`"b`":7}`n{`"b`":6}`n")
    [void](Update-LedgerCache -Cache $c -Path $p)
    Assert-Equal 4 $c.Rows.Count 'rows after replace'; Assert-Equal 9 $c.Rows[0].b 'first row from new file'
}
Test-Case 'one-item and empty arrays stay arrays in JSON' {
    $p = Join-Path $io 'arr.json'
    Write-JsonAtomic -Path $p -Object ([pscustomobject]@{ one = @('x'); none = @() })
    Write-JsonAtomic -Path $p -Object ([pscustomobject]@{ one = @('y'); none = @() })
    $t = [IO.File]::ReadAllText($p) -replace '\s', ''
    Assert-True ($t -match '"one":\["y"\]') 'one-item array'; Assert-True ($t -match '"none":\[\]') 'empty array'
    Assert-Equal 0 @(Get-ChildItem -LiteralPath $io -Filter '*.tmp' -Force).Count 'temp files left'
}
Test-Case 'only one caller can hold a lock; a stale lock is taken over' {
    $lp = Join-Path $io 'locks/test.lock'
    $h1 = Enter-FileLock -LockPath $lp -Owner 'one'
    $h2 = Enter-FileLock -LockPath $lp -Owner 'two'
    Assert-True ($null -ne $h1) 'first lock'; Assert-True ($null -eq $h2) 'second lock refused'
    (Get-Item -LiteralPath $lp).LastWriteTimeUtc = [DateTime]::UtcNow.AddMinutes(-5)
    $h3 = Enter-FileLock -LockPath $lp -StaleSeconds 30 -Owner 'three'
    Assert-True ($null -ne $h3) 'stale lock replaced'
    Exit-FileLock $h3; Assert-True (-not (Test-Path -LiteralPath $lp)) 'released'
}

Section 'Schedule seeding from the page'
$sched = Join-Path $WorkDir 'schedule.json'
Test-Case 'seeder builds unique keys, multi-day units and eligible roles' {
    & (Join-Path $root 'scripts/data/New-ScheduleFromPage.ps1') -OutFile $sched | Out-Null
    $s = (Read-JsonFile -Path $sched).sessions
    Assert-True (@($s).Count -gt 100) 'many sessions'
    Assert-Equal @($s).Count @($s | Select-Object -ExpandProperty sessionKey -Unique).Count 'unique keys'
    $multi = @($s | Where-Object { $_.unitKey -ne $_.sessionKey })
    Assert-True ($multi.Count -gt 0) 'multi-day sessions exist'
    foreach ($m in $multi) { Assert-True (@($s | Where-Object { $_.sessionKey -eq $m.unitKey }).Count -eq 1) "unit $($m.unitKey) exists" }
    Assert-True (@($s[0].eligibleRoles).Count -gt 0) 'eligible roles'
}
Test-Case 'session keys match what the page bridge builds' {
    $js = [IO.File]::ReadAllText((Join-Path $shareOf['optionB_softLock'] 'web/schedulerBridge.js'))
    Assert-True ($js.Contains("const SK = s => s.d + ' ' + s.st + ' | ' + s.loc + ' | ' + s.sc;")) 'bridge key formula'
}

if (-not $Quick) {
    function New-TestShare([string]$Variant) {
        $dst = Join-Path $WorkDir "share_$Variant"
        Copy-Item -LiteralPath $shareOf[$Variant] -Destination $dst -Recurse -Force
        $small = [pscustomobject]@{ schemaVersion = 2; generatedUtc = [DateTime]::UtcNow.ToString('o'); sessions = @(
                (New-Sess 'C1' 10 -Roles @('Nurse')), (New-Sess 'D1' 3 -Unit 'D1'), (New-Sess 'D2' 3 -Unit 'D1' -Date '2099-01-06')) }
        Write-JsonAtomic -Path (Join-Path $dst 'data/schedule.json') -Object $small
        return $dst
    }
    $job = {
        param($Share, $I, $Gate, $Keys)
        $ErrorActionPreference = 'Stop'
        . (Join-Path $Share 'lib/SchedulerCommon.ps1'); . (Join-Path $Share 'lib/VariantWriter.ps1')
        $cfg = Get-SchedulerConfig -ShareRoot $Share
        $cache = New-LedgerCache
        Invoke-SchedulerWarmup -Config $cfg -Cache $cache     # same as a real watcher at start-up
        [IO.File]::WriteAllText((Join-Path $Gate "ready_$I"), 'x')
        while (-not (Test-Path -LiteralPath (Join-Path $Gate 'go'))) { Start-Sleep -Milliseconds 20 }
        $sub = [pscustomobject]@{ submissionId = [guid]::NewGuid().ToString('N'); submittedUtc = [DateTime]::UtcNow.ToString('o'); action = 'Register'
                                  email = "user$I@va.gov"; name = "User $I"; role = 'Nurse'; sessionKeys = $Keys; userName = "u$I"; machine = "pc$I" }
        $r = Invoke-VariantSubmit -Config $cfg -Submission $sub -Cache $cache
        $deadline = (Get-Date).AddSeconds(90)
        while ($r.Code -eq 202 -and (Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 500
            $st = Get-VariantStatus -Config $cfg -SubmissionId $sub.submissionId -Cache $cache
            if ($st.state -eq 'Done') { $r = @{ Code = 200; Body = $st } }
        }
        $st = ''; $timing = $null
        if ($r.Body.PSObject.Properties['results']) { $st = @($r.Body.results | ForEach-Object { $_.status }) -join ',' }
        if ($r.Body.PSObject.Properties['timing']) { $timing = $r.Body.timing }
        [pscustomobject]@{ I = $I; Code = $r.Code; Statuses = $st; State = [string]$r.Body.state; Timing = $timing }
    }
    foreach ($v in $variants) {
        Section "End-to-end: $v with $Concurrency separate processes at once"
        $share = New-TestShare $v
        & (Join-Path $share 'admin/Publish-Snapshot.ps1') -ShareRoot $share | Out-Null
        $gate = Join-Path $WorkDir "gate_$v"; New-Item -ItemType Directory -Path $gate -Force | Out-Null
        $keys = @('C1')
        $jobs = @(1..$Concurrency | ForEach-Object { Start-Job -ScriptBlock $job -ArgumentList $share, $_, $gate, $keys })
        $deadline = (Get-Date).AddSeconds(180)
        while (@(Get-ChildItem -LiteralPath $gate -Filter 'ready_*').Count -lt $Concurrency -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 200 }
        $t0 = Get-Date
        [IO.File]::WriteAllText((Join-Path $gate 'go'), 'x')
        $out = @($jobs | Wait-Job -Timeout 240 | Receive-Job -ErrorAction Continue)
        $secs = [Math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
        $jobs | Remove-Job -Force
        $held = @($out | Where-Object { $_.Timing } | ForEach-Object { [int]$_.Timing.heldMs })
        if ($held.Count) { Write-Host ("  lock held per submit: avg {0} ms, max {1} ms" -f [int](($held | Measure-Object -Average).Average), ($held | Measure-Object -Maximum).Maximum) }
        $ledger = Read-Ledger -Path (Join-Path $share 'data/registrations.ndjson')
        $snap = Read-JsonFile -Path (Join-Path $share 'data/snapshots/sessions.json')
        $c1 = $snap.sessions | Where-Object { $_.sessionKey -eq 'C1' }
        Test-Case "every request answered ($Concurrency in ${secs}s)" { Assert-Equal $Concurrency @($out | Where-Object { $_.Code -eq 200 }).Count 'answered with 200' }
        Test-Case 'never overbooked: 10 confirmed, the rest waitlisted' {
            Assert-Equal 10 @($out | Where-Object { $_.Statuses -eq 'Confirmed' }).Count 'confirmed answers'
            Assert-Equal ($Concurrency - 10) @($out | Where-Object { $_.Statuses -eq 'Waitlisted' }).Count 'waitlisted answers'
            Assert-Equal 10 $c1.seatsTaken 'snapshot taken'; Assert-Equal ($Concurrency - 10) $c1.seatsWaitlisted 'snapshot waitlisted'
        }
        Test-Case 'ledger has exactly one row per request and no lock files are left' {
            Assert-Equal $Concurrency @($ledger).Count 'ledger rows'
            Assert-Equal $Concurrency @($ledger | Select-Object -ExpandProperty submissionId -Unique).Count 'unique submissions'
            $left = @(Get-ChildItem -LiteralPath (Join-Path $share 'data/locks') -Recurse -File | Where-Object { $_.Name -ne '.gitkeep' })
            Assert-Equal 0 $left.Count 'leftover lock/ticket files'
        }
        Test-Case 'published snapshot equals a fresh recount' {
            $sch = (Read-JsonFile -Path (Join-Path $share 'data/schedule.json')).sessions
            $fresh = Get-SeatSummary -Sessions $sch -Ledger $ledger
            foreach ($f in $fresh) { $p = $snap.sessions | Where-Object { $_.sessionKey -eq $f.sessionKey }; Assert-Equal $f.seatsTaken $p.seatsTaken "$($f.sessionKey) taken" }
        }
        if ($v -eq 'optionAC_inboxIngest') {
            Test-Case 'replaying an already-processed request adds nothing' {
                $f = @(Get-ChildItem -LiteralPath (Join-Path $share 'data/processed') -Recurse -Filter '*.json')[0]
                Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $share 'data/inbox')
                & (Join-Path $share 'ingest/Invoke-SchedulerIngest.ps1') -ShareRoot $share | Out-Null
                $l2 = Read-Ledger -Path (Join-Path $share 'data/registrations.ndjson')
                Assert-Equal $Concurrency @($l2).Count 'ledger rows'
                Assert-Equal 0 @(Get-ChildItem -LiteralPath (Join-Path $share 'data/inbox') -Filter '*.json').Count 'inbox empty'
            }
        }
    }

    Section 'Watcher HTTP API (each variant)'
    foreach ($v in $variants) {
        $share = Join-Path $WorkDir "share_$v"
        $port = Get-Random -Minimum 41000 -Maximum 48999
        $tok = [guid]::NewGuid().ToString('N')
        $proc = Start-Process -FilePath $exe -ArgumentList @('-NoProfile', '-File', (Join-Path $share 'watcher/Start-SchedulerWatcher.ps1'), '-ShareRoot', $share, '-Port', $port, '-Token', $tok, '-IdleMinutes', '2') -PassThru
        $base = "http://127.0.0.1:$port"
        $up = $false
        for ($i = 0; $i -lt 60 -and -not $up; $i++) { Start-Sleep -Milliseconds 250; try { $null = Invoke-WebRequest -Uri "$base/api/ping" -UseBasicParsing -TimeoutSec 2; $up = $true } catch { } }
        function Get-Code([string]$Url, [hashtable]$Headers = @{}, [string]$Method = 'GET', [string]$Body = $null) {
            try {
                $p = @{ Uri = $Url; UseBasicParsing = $true; Headers = $Headers; Method = $Method; TimeoutSec = 30 }
                if ($Body) { $p.Body = $Body; $p.ContentType = 'application/json' }
                return [int](Invoke-WebRequest @p).StatusCode
            } catch { if ($_.Exception.Response) { return [int]$_.Exception.Response.StatusCode } ; return -1 }
        }
        $hdr = @{ 'X-Scheduler-Token' = $tok }
        Test-Case "${v}: watcher starts and serves the page without a token" { Assert-True $up 'ping'; Assert-Equal 200 (Get-Code "$base/") 'index'; Assert-Equal 200 (Get-Code "$base/schedulerBridge.js") 'bridge'; Assert-Equal 200 (Get-Code "$base/help.html") 'help' }
        Test-Case "${v}: API refuses a missing token, a foreign origin and path traversal" {
            Assert-Equal 403 (Get-Code "$base/api/context") 'no token'
            Assert-Equal 403 (Get-Code "$base/api/submit" (@{ 'X-Scheduler-Token' = $tok; Origin = 'http://evil.example' }) 'POST' '{}') 'foreign origin'
            Assert-True ((Get-Code "$base/..%2f..%2fconfig/schedulerConfig.json") -in 403, 404) 'traversal'
            Assert-Equal 404 (Get-Code "$base/config/schedulerConfig.json") 'config not served'
        }
        Test-Case "${v}: context, sessions, submit and cancel" {
            $ctx = Invoke-RestMethod -Uri "$base/api/context" -Headers $hdr
            Assert-Equal $v $ctx.variant 'variant'
            $ses = Invoke-RestMethod -Uri "$base/api/sessions" -Headers $hdr
            Assert-True (@($ses.sessions).Count -eq 3) 'sessions'
            $body = '{"action":"Register","email":"http.test@va.gov","name":"Http Test","role":"Nurse","sessionKeys":["D1","D2"]}'
            $r = Invoke-RestMethod -Uri "$base/api/submit" -Headers $hdr -Method Post -Body $body -ContentType 'application/json'
            Assert-Equal 'Done' $r.state 'submit state'; Assert-Equal 'Confirmed' $r.results[0].status 'confirmed'
            $c = Invoke-RestMethod -Uri "$base/api/submit" -Headers $hdr -Method Post -Body '{"action":"Cancel","email":"http.test@va.gov","sessionKeys":["D1","D2"]}' -ContentType 'application/json'
            Assert-Equal 'Cancelled' $c.results[0].outcome 'cancelled'
            Assert-Equal 400 (Get-Code "$base/api/submit" $hdr 'POST' '{"email":"bad","sessionKeys":[]}') 'bad body'
        }
        try { $null = Invoke-WebRequest -Uri "$base/api/bye?t=$tok" -Method Post -UseBasicParsing -TimeoutSec 5 } catch { }
        if (-not $proc.WaitForExit(40000)) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
        Test-Case "${v}: watcher exits after the page says goodbye" { Assert-True $proc.HasExited 'exited' }
    }

    Section 'Developer scripts on a test share (deploy, stress, health, export, maintenance)'
    $scripts = Join-Path $root 'scripts'
    foreach ($v in $variants) {
        $ds = Join-Path $WorkDir "dev_${v}_test"
        Test-Case "${v}: initialize and publish (publish.json records every code file)" {
            & (Join-Path $scripts 'deploy/Initialize-ShareLayout.ps1') -ShareRoot $ds -Variant $v 6>$null | Out-Null
            & (Join-Path $scripts 'deploy/Publish-ToShare.ps1') -ShareRoot $ds -Variant $v -IncludeReadinessTool 6>$null | Out-Null
            $pub = Read-JsonFile -Path (Join-Path $ds 'publish.json')
            Assert-Equal $v $pub.variant 'variant'
            Assert-True (@($pub.files | Where-Object { $_.path -eq 'lib/VariantWriter.ps1' }).Count -eq 1) 'manifest lists lib/VariantWriter.ps1'
            Assert-True (Test-Path -LiteralPath (Join-Path $ds 'tools/Check-My-Computer.bat')) 'readiness tool published'
        }
        Test-Case "${v}: publishing the other variant over this share is refused" {
            $other = @($variants | Where-Object { $_ -ne $v })[0]
            $threw = $false
            try { & (Join-Path $scripts 'deploy/Publish-ToShare.ps1') -ShareRoot $ds -Variant $other 6>$null | Out-Null } catch { $threw = $true }
            Assert-True $threw 'refused'
        }
        Test-Case "${v}: stress test from 3 processes keeps every invariant" {
            & (Join-Path $scripts 'testing/Invoke-ShareStressTest.ps1') -ShareRoot $ds -Mode Prepare -Seats 3 6>$null | Out-Null
            & (Join-Path $scripts 'testing/Invoke-ShareStressTest.ps1') -ShareRoot $ds -Mode Run -RunId t1 -Processes 3 -SubmitsPerProcess 2 -StartAtUtc ([DateTime]::UtcNow.AddSeconds(8).ToString('o')) 6>$null | Out-Null
            & (Join-Path $scripts 'testing/Invoke-ShareStressTest.ps1') -ShareRoot $ds -Mode Verify -RunId t1 6>$null | Out-Null
            Assert-Equal 0 $LASTEXITCODE 'verify exit code'
        }
        Test-Case "${v}: health is OK, then flags an edited file and a stale lock, and -Fix clears the lock" {
            $rep = & (Join-Path $scripts 'maintenance/Get-SchedulerHealth.ps1') -ShareRoot $ds -PassThru 6>$null
            Assert-Equal 'OK' $rep.status "status ($(@($rep.results | Where-Object { $_.Status -ne 'OK' } | ForEach-Object { $_.Area + ': ' + $_.Detail }) -join ' | '))"
            Add-Content -LiteralPath (Join-Path $ds 'web/help.html') -Value '<!-- edited -->'
            $stale = Join-Path $ds 'data/locks/old.lock'; [IO.File]::WriteAllText($stale, 'x'); (Get-Item -LiteralPath $stale).LastWriteTimeUtc = [DateTime]::UtcNow.AddMinutes(-10)
            $rep = & (Join-Path $scripts 'maintenance/Get-SchedulerHealth.ps1') -ShareRoot $ds -Fix -PassThru 6>$null
            Assert-Equal 'Fail' (@($rep.results | Where-Object { $_.Area -eq 'code' })[0].Status) 'code check'
            Assert-True (-not (Test-Path -LiteralPath $stale)) 'stale lock removed'
        }
        Test-Case "${v}: republish restores the code and removes files the new version does not have" {
            [IO.File]::WriteAllText((Join-Path $ds 'lib/Leftover.ps1'), '# old')
            & (Join-Path $scripts 'deploy/Publish-ToShare.ps1') -ShareRoot $ds -Variant $v 6>$null | Out-Null
            Assert-True (-not (Test-Path -LiteralPath (Join-Path $ds 'lib/Leftover.ps1'))) 'leftover removed'
            $rep = & (Join-Path $scripts 'maintenance/Get-SchedulerHealth.ps1') -ShareRoot $ds -PassThru 6>$null
            Assert-Equal 'OK' (@($rep.results | Where-Object { $_.Area -eq 'code' })[0].Status) 'code check after republish'
        }
        Test-Case "${v}: export matches the recount (seat columns, e-mail list, ISO timestamps)" {
            $out = Join-Path $WorkDir "export_$v"
            & (Join-Path $scripts 'reporting/Export-RegistrationsToCsv.ps1') -ShareRoot $ds -OutDir $out 6>$null | Out-Null
            $sess = @(Import-Csv -LiteralPath (Join-Path $out 'sessions.csv'))
            $regs = @(Import-Csv -LiteralPath (Join-Path $out 'registrations.csv'))
            Assert-Equal 3 $sess.Count 'session rows'
            foreach ($s in $sess) {
                $active = @($regs | Where-Object { $_.SessionKey_text -eq $s.SessionKey_text -and $_.RegistrationStatus_text -eq 'Active' })
                Assert-Equal ([int]$s.SeatsTaken_number) $active.Count "$($s.SessionKey_text) taken"
                Assert-Equal (@($s.RegisteredStudentEmails_multitext -split '; ' | Where-Object { $_ }).Count) $active.Count "$($s.SessionKey_text) e-mail list"
            }
            Assert-True (@($regs | Where-Object { $_.SubmittedAt_datetime -notmatch '^\d{4}-\d{2}-\d{2}T' }).Count -eq 0) 'SubmittedAt is ISO 8601'
        }
        Test-Case "${v}: daily maintenance backs up on and off the share, then exits with the health code" {
            $bk = Join-Path $WorkDir "backup_$v"
            & (Join-Path $scripts 'maintenance/Invoke-DailyMaintenance.ps1') -ShareRoot $ds -LocalBackupDir $bk 6>$null | Out-Null
            Assert-Equal 0 $LASTEXITCODE 'exit code'
            Assert-True (@(Get-ChildItem -LiteralPath $bk -Recurse -Filter 'registrations.ndjson').Count -eq 1) 'off-share ledger copy'
            Assert-True (@(Get-ChildItem -LiteralPath (Join-Path $ds 'data/archive/daily') -Recurse -Filter 'registrations.ndjson').Count -eq 1) 'on-share ledger copy'
        }
    }
}

Section 'Windows PowerShell 5.1 compatibility (static)'
Test-Case 'no PowerShell 7-only syntax, parameters or .NET calls' {
    $p = & (Join-Path $PSScriptRoot 'Test-WindowsPowerShellCompat.ps1') -PassThru
    if (@($p).Count -gt 0) { throw (@($p | ForEach-Object { "$($_.File):$($_.Line) $($_.Problem)" }) -join '; ') }
}

Remove-Item -LiteralPath $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
Write-Host ("`n{0} passed, {1} failed  (PowerShell {2}, {3})" -f $script:pass, $script:fail, $PSVersionTable.PSVersion, $PSVersionTable.PSEdition)
if ($script:fail -gt 0) { $script:failures | ForEach-Object { Write-Host "  - $_" -ForegroundColor Red }; exit 1 }

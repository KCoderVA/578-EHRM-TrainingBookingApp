# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  The ONE writer: reads new submissions from the inbox, decides seats in a fixed order, appends the ledger,
  publishes the session snapshot and per-user files, and writes a status file for each submission.
.DESCRIPTION
  Run by the developer (or a scheduled task) from a single machine, with write access to the share. Because only this
  job changes the ledger and snapshot, many staff submitting at once can never overwrite each other. Re-running is
  safe: submissions already in the ledger are skipped, and all seat numbers are recounted from the ledger.
  Order of work: lock -> read -> decide -> append ledger -> publish snapshot/users/status -> move inbox files.
.NOTES
  Version 0.1.0 (scaffold, untested on a VA workstation). Windows PowerShell 5.1 compatible.
#>
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)][string]$ShareRoot)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/SchedulerCommon.ps1')
$cfg = Get-SchedulerConfig -ShareRoot $ShareRoot
$p = $cfg.Paths

# Single-instance lock: a second copy exits instead of racing the first.
$lockPath = Join-Path $p.Root 'data/ingest.lock'
$lock = $null
try { $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None') }
catch { Write-SchedulerLog -Dir $p.Logs -Component 'ingest' -Message 'another ingest is running; exiting'; return }

try {
    $snap = Read-JsonFile -Path $p.Snapshot
    if ($null -eq $snap) { throw "No snapshot at $($p.Snapshot). Seed it first (see docs/plans)." }
    $sessions = @($snap.sessions)

    $ledger = @()
    if (Test-Path -LiteralPath $p.Ledger) {
        $ledger = @(Get-Content -LiteralPath $p.Ledger -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json })
    }
    $known = @{}
    foreach ($row in $ledger) { $known[[string]$row.submissionId] = $true }

    $files = @(Get-ChildItem -LiteralPath $p.Inbox -Filter '*.json' -File | Sort-Object Name)
    $subs = @(); $bad = @()
    foreach ($f in $files) {
        try {
            $s = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($known.ContainsKey([string]$s.submissionId)) { $bad += [pscustomobject]@{ File = $f; Reason = 'already processed' } }
            else { $subs += $s }
        } catch { $bad += [pscustomobject]@{ File = $f; Reason = "unreadable: $($_.Exception.Message)" } }
    }

    $newRows = Resolve-Submissions -Sessions $sessions -Ledger $ledger -Submissions $subs
    if ($PSCmdlet.ShouldProcess($p.Ledger, "append $($newRows.Count) ledger rows")) {
        if ($newRows.Count -gt 0) {
            $lines = $newRows | ForEach-Object { $_ | ConvertTo-Json -Compress }
            Add-Content -LiteralPath $p.Ledger -Value $lines -Encoding UTF8
        }
        $ledger = @($ledger) + $newRows

        # Seat numbers are recounted from the whole ledger every run (self-healing).
        $summary = Get-SeatSummary -Sessions $sessions -Ledger $ledger
        $byKey = @{}; foreach ($x in $summary) { $byKey[$x.sessionKey] = $x }
        $out = foreach ($s in $sessions) {
            $c = $s.PSObject.Copy()
            $x = $byKey[[string]$s.sessionKey]
            foreach ($n in 'seatsTaken', 'seatsAvailable', 'seatsWaitlisted', 'status') { $c | Add-Member -NotePropertyName $n -NotePropertyValue $x.$n -Force }
            $c
        }
        $snap.sessions = @($out)
        $snap.generatedUtc = (Get-Date).ToUniversalTime().ToString('o')
        Write-JsonAtomic -Path $p.Snapshot -Object $snap -Depth 10

        # One published file per student, so a watcher only ever reads its own user's file.
        foreach ($g in ($ledger | Where-Object { $_.status -in 'Confirmed', 'Waitlisted' } | Group-Object { ([string]$_.email).ToLower() })) {
            $safe = ($g.Name -replace '[^a-z0-9@._-]', '_')
            Write-JsonAtomic -Path (Join-Path $p.Users ($safe + '.json')) -Object @($g.Group | ForEach-Object { [pscustomobject]@{ sessionKey = $_.sessionKey; status = $_.status } })
        }

        foreach ($s in $subs) {
            $mine = @($newRows | Where-Object { $_.submissionId -eq $s.submissionId } | ForEach-Object { [pscustomobject]@{ sessionKey = $_.sessionKey; status = $_.status; reason = $_.reason } })
            Write-JsonAtomic -Path (Join-Path $p.Status ($s.submissionId + '.json')) -Object ([pscustomobject]@{ state = 'Done'; processedUtc = (Get-Date).ToUniversalTime().ToString('o'); results = $mine })
        }

        # Only after everything above succeeded do inbox files move out.
        $day = Join-Path $p.Processed ((Get-Date).ToString('yyyy-MM-dd'))
        if (-not (Test-Path -LiteralPath $day)) { New-Item -ItemType Directory -Path $day | Out-Null }
        foreach ($f in $files) { Move-Item -LiteralPath $f.FullName -Destination $day -Force }
    }
    Write-SchedulerLog -Dir $p.Logs -Component 'ingest' -Message "processed $($subs.Count) submissions, $($newRows.Count) ledger rows, $($bad.Count) skipped"
}
finally { if ($lock) { $lock.Dispose() } }

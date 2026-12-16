# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Option B: soft-lock queue and direct writer. Dot-source after SchedulerCommon.ps1.
.DESCRIPTION
  The database files are never locked. Instead, a small "lock artifact" file in data\locks says "someone is writing".
    1. A watcher takes a numbered ticket (a new file in data\locks\queue). Ticket names sort in click order.
    2. It may write only when its ticket is first in line AND it can atomically create data\locks\write.lock
       (FileMode.CreateNew, so two watchers can never both succeed; a pre-check alone would be racy).
    3. It re-reads the ledger, decides seats, appends, republishes the snapshot, then deletes the lock and its ticket.
  Safety nets: tickets and locks older than staleSeconds belong to a crashed watcher and are removed; a writer that
  holds the lock longer than maxHoldSeconds aborts; waiting longer than timeoutSeconds returns state=Busy.
  Known limit: staleness compares file times written by different PCs, so large clock differences between PCs
  would need a larger staleSeconds (see docs/research).
.NOTES
  Version 0.2.0. Windows PowerShell 5.1 compatible.
#>

Set-StrictMode -Version 2.0

function Enter-SoftLock {
    param([Parameter(Mandatory)][string]$LockDir, [int]$TimeoutSeconds = 60, [int]$StaleSeconds = 30, [int]$RetryMinMs = 150, [int]$RetryMaxMs = 400, [string]$Owner = '')
    $queue = Join-Path $LockDir 'queue'
    if (-not (Test-Path -LiteralPath $queue)) { New-Item -ItemType Directory -Path $queue -Force | Out-Null }
    $ticketName = '{0:D19}_{1}.ticket' -f [DateTime]::UtcNow.Ticks, [guid]::NewGuid().ToString('N')
    $ticket = Join-Path $queue $ticketName
    [IO.File]::WriteAllText($ticket, $Owner)
    $lockPath = Join-Path $LockDir 'write.lock'
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    $rand = New-Object Random
    try {
        while ([DateTime]::UtcNow -lt $deadline) {
            try { (Get-Item -LiteralPath $ticket).LastWriteTimeUtc = [DateTime]::UtcNow } catch { }
            $tickets = @(Get-ChildItem -LiteralPath $queue -Filter '*.ticket' -File | Sort-Object Name)
            foreach ($t in $tickets) {
                if ($t.Name -ne $ticketName -and ([DateTime]::UtcNow - $t.LastWriteTimeUtc).TotalSeconds -gt $StaleSeconds) {
                    Remove-Item -LiteralPath $t.FullName -Force -ErrorAction SilentlyContinue
                }
            }
            $first = @(Get-ChildItem -LiteralPath $queue -Filter '*.ticket' -File | Sort-Object Name | Select-Object -First 1)
            if ($first.Count -eq 1 -and $first[0].Name -eq $ticketName) {
                if (Test-Path -LiteralPath $lockPath) {
                    $age = ([DateTime]::UtcNow - (Get-Item -LiteralPath $lockPath).LastWriteTimeUtc).TotalSeconds
                    if ($age -gt $StaleSeconds) { Remove-Item -LiteralPath $lockPath -Force -ErrorAction SilentlyContinue }
                }
                try {
                    $fs = [IO.File]::Open($lockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
                    $bytes = [Text.Encoding]::UTF8.GetBytes($Owner); $fs.Write($bytes, 0, $bytes.Length); $fs.Flush()
                    return [pscustomobject]@{ Stream = $fs; LockPath = $lockPath; Ticket = $ticket; AcquiredUtc = [DateTime]::UtcNow }
                } catch [IO.IOException] { }
            }
            Start-Sleep -Milliseconds $rand.Next($RetryMinMs, $RetryMaxMs + 1)
        }
    } catch { Remove-Item -LiteralPath $ticket -Force -ErrorAction SilentlyContinue; throw }
    Remove-Item -LiteralPath $ticket -Force -ErrorAction SilentlyContinue
    return $null
}

function Exit-SoftLock {
    param([Parameter(Mandatory)]$Handle)
    try { $Handle.Stream.Dispose() } catch { }
    Remove-Item -LiteralPath $Handle.LockPath -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $Handle.Ticket -Force -ErrorAction SilentlyContinue
}

function Add-LedgerLines {
    # Append only; never rewrites earlier rows. Flushes to disk before returning.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$Lines)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $fs = [IO.File]::Open($Path, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    try {
        $sw = New-Object IO.StreamWriter($fs, (New-Object Text.UTF8Encoding($false)))
        foreach ($l in $Lines) { $sw.WriteLine($l) }
        $sw.Flush(); $fs.Flush()
    } finally { $fs.Dispose() }
}

function Submit-RegistrationDirect {
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)]$Submission)
    $p = $Config.Paths
    $sl = $Config.Settings.softLock
    $handle = Enter-SoftLock -LockDir $p.Locks -TimeoutSeconds ([int]$sl.timeoutSeconds) -StaleSeconds ([int]$sl.staleSeconds) -RetryMinMs ([int]$sl.retryMinMs) -RetryMaxMs ([int]$sl.retryMaxMs) -Owner ("$env:COMPUTERNAME $($Submission.submissionId)")
    if ($null -eq $handle) { return [pscustomobject]@{ submissionId = $Submission.submissionId; state = 'Busy'; message = 'The scheduler is busy. Please press Submit again in a moment.' } }
    try {
        $snap = Read-JsonFile -Path $p.Snapshot
        if ($null -eq $snap) { throw "No snapshot at $($p.Snapshot)" }
        $sessions = @($snap.sessions)
        $ledger = @()
        if (Test-Path -LiteralPath $p.Ledger) {
            $ledger = @(Get-Content -LiteralPath $p.Ledger -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json })
        }
        $dup = @($ledger | Where-Object { [string]$_.submissionId -eq [string]$Submission.submissionId })
        if ($dup.Count -eq 0) {
            $newRows = Resolve-Submissions -Sessions $sessions -Ledger $ledger -Submissions @($Submission)
            if (@($newRows).Count -gt 0) { Add-LedgerLines -Path $p.Ledger -Lines @($newRows | ForEach-Object { $_ | ConvertTo-Json -Compress }) }
            $ledger = @($ledger) + @($newRows)
        } else { $newRows = $dup }

        $summary = Get-SeatSummary -Sessions $sessions -Ledger $ledger
        $byKey = @{}; foreach ($x in $summary) { $byKey[$x.sessionKey] = $x }
        $out = foreach ($s in $sessions) {
            $c = $s.PSObject.Copy(); $x = $byKey[[string]$s.sessionKey]
            foreach ($n in 'seatsTaken', 'seatsAvailable', 'seatsWaitlisted', 'status') { $c | Add-Member -NotePropertyName $n -NotePropertyValue $x.$n -Force }
            $c
        }
        $snap.sessions = @($out)
        $snap.generatedUtc = (Get-Date).ToUniversalTime().ToString('o')
        Write-JsonAtomic -Path $p.Snapshot -Object $snap -Depth 10

        $mail = ([string]$Submission.email).ToLower()
        $mine = @($ledger | Where-Object { ([string]$_.email).ToLower() -eq $mail -and $_.status -in 'Confirmed', 'Waitlisted' } | ForEach-Object { [pscustomobject]@{ sessionKey = $_.sessionKey; status = $_.status } })
        Write-JsonAtomic -Path (Join-Path $p.Users (($mail -replace '[^a-z0-9@._-]', '_') + '.json')) -Object $mine
        $results = @($newRows | ForEach-Object { [pscustomobject]@{ sessionKey = $_.sessionKey; status = $_.status; reason = $_.reason } })
        $res = [pscustomobject]@{ submissionId = $Submission.submissionId; state = 'Done'; processedUtc = (Get-Date).ToUniversalTime().ToString('o'); results = $results }
        Write-JsonAtomic -Path (Join-Path $p.Status ($Submission.submissionId + '.json')) -Object $res
        $held = ([DateTime]::UtcNow - $handle.AcquiredUtc).TotalSeconds
        if ($held -gt [int]$sl.maxHoldSeconds) { Write-SchedulerLog -Dir $p.Logs -Component 'softlock' -Message "lock held $([int]$held)s (over maxHoldSeconds)" }
        return $res
    } finally { Exit-SoftLock -Handle $handle }
}

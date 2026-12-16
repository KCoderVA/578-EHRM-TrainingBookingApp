# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  OPTION B write model (primary): every user's own watcher writes straight to the central ledger, taking turns
  through a soft-lock queue. Dot-source after SchedulerCommon.ps1. Defines the variant contract:
  Invoke-VariantSubmit, Get-VariantStatus, Invoke-VariantRepublish.
.DESCRIPTION
  The ledger and snapshot are never locked by the operating system for longer than one append. Coordination uses
  small "lock artifact" files in data\locks:
    1. The watcher drops a ticket in data\locks\queue. Ticket names start with the time, so they sort in click order.
    2. When its ticket is first in line, it creates data\locks\write.lock with FileMode.CreateNew. Only one PC can
       win that (the file server guarantees it), so a race between two "is anyone writing?" checks cannot happen.
    3. Holding the lock (normally well under a second): read only the new ledger rows, decide seats, append,
       republish the seat snapshot, delete the lock and the ticket.
  Safety nets: tickets/locks older than softLock.staleSeconds (default 30) were left by a crashed PC and are
  removed; before appending, the writer re-checks the lock is still its own; waiting longer than
  softLock.timeoutSeconds (default 90) returns "Busy" so the page can ask the user to press Submit again.
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible.
#>

Set-StrictMode -Version 2.0
$script:VariantName = 'optionB_softLock'

function Enter-SoftLock {
    param([Parameter(Mandatory)][string]$LockDir, [int]$TimeoutSeconds = 90, [int]$StaleSeconds = 30, [int]$RetryMinMs = 150,
          [int]$RetryMaxMs = 400, [int]$TicketRefreshSeconds = 5, [string]$Owner = '')
    $queue = Join-Path $LockDir 'queue'
    if (-not (Test-Path -LiteralPath $queue)) { New-Item -ItemType Directory -Path $queue -Force | Out-Null }
    $started = [DateTime]::UtcNow
    $ticketName = '{0:D19}_{1}.ticket' -f (Get-ShareNowUtc -Dir $LockDir).Ticks, [guid]::NewGuid().ToString('N')
    $ticket = Join-Path $queue $ticketName
    [IO.File]::WriteAllText($ticket, $Owner)
    $lockPath = Join-Path $LockDir 'write.lock'
    $deadline = $started.AddSeconds($TimeoutSeconds)
    $lastRefresh = $started
    $rand = New-Object Random
    $maxAhead = 0
    try {
        while ($true) {
            if (([DateTime]::UtcNow - $lastRefresh).TotalSeconds -ge $TicketRefreshSeconds) {
                try { (Get-Item -LiteralPath $ticket -ErrorAction Stop).LastWriteTimeUtc = Get-ShareNowUtc -Dir $LockDir } catch { }
                $lastRefresh = [DateTime]::UtcNow
            }
            $shareNow = Get-ShareNowUtc -Dir $LockDir
            $ahead = 0; $mine = $false
            foreach ($t in @(Get-ChildItem -LiteralPath $queue -Filter '*.ticket' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
                if ($t.Name -eq $ticketName) { $mine = $true; break }
                if (($shareNow - $t.LastWriteTimeUtc).TotalSeconds -gt $StaleSeconds) { Remove-Item -LiteralPath $t.FullName -Force -ErrorAction SilentlyContinue; continue }
                $ahead++
            }
            # Someone judged our ticket stale (for example a long network pause): put it back in the same place.
            if (-not $mine) { [IO.File]::WriteAllText($ticket, $Owner) }
            if ($ahead -gt $maxAhead) { $maxAhead = $ahead }
            if ($ahead -eq 0) {
                $h = Enter-FileLock -LockPath $lockPath -TimeoutSeconds 0 -StaleSeconds $StaleSeconds -Owner $Owner
                if ($null -ne $h) {
                    $h | Add-Member -NotePropertyName Ticket -NotePropertyValue $ticket
                    $h | Add-Member -NotePropertyName Owner -NotePropertyValue $Owner
                    $h | Add-Member -NotePropertyName WaitedMs -NotePropertyValue ([int]([DateTime]::UtcNow - $started).TotalMilliseconds)
                    $h | Add-Member -NotePropertyName MaxAhead -NotePropertyValue $maxAhead
                    return $h
                }
            }
            if ([DateTime]::UtcNow -ge $deadline) { break }
            $sleep = [Math]::Min(1000, $RetryMinMs + 40 * $ahead) + $rand.Next(0, [Math]::Max(1, $RetryMaxMs - $RetryMinMs))
            Start-Sleep -Milliseconds $sleep
        }
    } catch {
        Remove-Item -LiteralPath $ticket -Force -ErrorAction SilentlyContinue
        throw
    }
    Remove-Item -LiteralPath $ticket -Force -ErrorAction SilentlyContinue
    return $null
}

function Test-SoftLockOwned {
    # True when write.lock still holds our owner text (nobody removed it as stale and took over).
    param([Parameter(Mandatory)]$Handle)
    try { return ([IO.File]::ReadAllText($Handle.LockPath)).StartsWith($Handle.Owner + ' |') } catch { return $false }
}

function Exit-SoftLock {
    param($Handle)
    if ($null -eq $Handle) { return }
    if (Test-SoftLockOwned -Handle $Handle) { Exit-FileLock -Handle $Handle }
    Remove-Item -LiteralPath $Handle.Ticket -Force -ErrorAction SilentlyContinue
}

function Enter-VariantWriteLock {
    param([Parameter(Mandatory)]$Config, [string]$Owner)
    $sl = $Config.Settings.softLock
    return Enter-SoftLock -LockDir $Config.Paths.Locks -TimeoutSeconds ([int]$sl.timeoutSeconds) -StaleSeconds ([int]$sl.staleSeconds) `
        -RetryMinMs ([int]$sl.retryMinMs) -RetryMaxMs ([int]$sl.retryMaxMs) -TicketRefreshSeconds ([int]$sl.ticketRefreshSeconds) -Owner $Owner
}

function Invoke-VariantSubmit {
    # Returns @{ Code = HTTP status; Body = result object }. 200 = decided now; 503 = queue timed out (try again).
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)]$Submission, [Parameter(Mandatory)][hashtable]$Cache)
    $p = $Config.Paths; $reg = $Config.Settings.registration
    $owner = 'submit {0} {1}' -f $Submission.submissionId, [guid]::NewGuid().ToString('N')
    $h = Enter-VariantWriteLock -Config $Config -Owner $owner
    if ($null -eq $h) {
        return @{ Code = 503; Body = [pscustomobject]@{ submissionId = $Submission.submissionId; state = 'Busy'; message = 'The scheduler is very busy. Please press Submit again in a moment.' } }
    }
    try {
        $sch = Get-Schedule -Config $Config
        [void](Update-LedgerCache -Cache $Cache -Path $p.Ledger)
        $tracker = Get-LedgerTracker -Cache $Cache -Schedule $sch
        $r = Resolve-Submissions -Sessions $sch.Sessions -Tracker $tracker -Submissions @($Submission) `
            -CloseMinutesBefore ([int]$reg.closeMinutesBefore) -EnforceRoleEligibility ([bool]$reg.enforceRoleEligibility)
        if ($r.Rows.Count -gt 0) {
            if (-not (Test-SoftLockOwned -Handle $h)) {
                Reset-LedgerCache -Cache $Cache
                Write-SchedulerLog -Dir $p.Logs -Component 'softlock' -Message "lock lost before append ($($Submission.submissionId)); nothing written"
                return @{ Code = 503; Body = [pscustomobject]@{ submissionId = $Submission.submissionId; state = 'Busy'; message = 'The scheduler was interrupted. Please press Submit again.' } }
            }
            $tracker = Save-DecidedRows -Cache $Cache -Path $p.Ledger -Schedule $sch -Rows $r.Rows
            [void](Publish-SessionSnapshot -Config $Config -Sessions $sch.Sessions -Tracker $tracker -ScheduleGeneratedUtc $sch.GeneratedUtc)
        }
        $held = [int]([DateTime]::UtcNow - $h.AcquiredUtc).TotalMilliseconds
        if ($held -gt 1000 * [int]$Config.Settings.softLock.maxHoldSeconds) { Write-SchedulerLog -Dir $p.Logs -Component 'softlock' -Message "lock held ${held}ms (over maxHoldSeconds)" }
        $res = $r.Results[0]
        $res | Add-Member -NotePropertyName timing -NotePropertyValue ([pscustomobject]@{ waitedMs = $h.WaitedMs; heldMs = $held; queueAhead = $h.MaxAhead }) -Force
        return @{ Code = 200; Body = $res }
    } finally { Exit-SoftLock -Handle $h }
}

function Get-VariantStatus {
    # Option B answers every submit immediately, so there is nothing to poll.
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$SubmissionId, [hashtable]$Cache)
    return [pscustomobject]@{ submissionId = $SubmissionId; state = 'Unknown'; message = 'Option B returns results immediately.' }
}

function Invoke-VariantRepublish {
    # Recounts every seat from the ledger and republishes the snapshot (after the schedule or capacities change).
    param([Parameter(Mandatory)]$Config)
    $h = Enter-VariantWriteLock -Config $Config -Owner ('republish ' + [guid]::NewGuid().ToString('N'))
    if ($null -eq $h) { throw 'Could not get the write lock to republish (queue busy).' }
    try {
        $sch = Get-Schedule -Config $Config
        $cache = Update-LedgerCache -Cache (New-LedgerCache) -Path $Config.Paths.Ledger
        return Publish-SessionSnapshot -Config $Config -Sessions $sch.Sessions -Tracker (Get-LedgerTracker -Cache $cache -Schedule $sch) -ScheduleGeneratedUtc $sch.GeneratedUtc
    } finally { Exit-SoftLock -Handle $h }
}

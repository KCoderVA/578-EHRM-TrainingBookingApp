# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  HYBRID OPTION A/C write model: every submit is saved as its own new file in data\inbox (nobody ever edits a
  shared file), and an ingest step decides seats and appends the ledger. Dot-source after SchedulerCommon.ps1.
  Defines the variant contract: Invoke-VariantSubmit, Get-VariantStatus, Invoke-VariantRepublish.
.DESCRIPTION
  Who runs the ingest step (config ingest.mode):
    hybrid        (default) Option C: right after saving a request, the user's own watcher tries to take
                  data\locks\ingest.lock (FileMode.CreateNew, so only one PC wins) and processes the whole inbox,
                  then answers immediately. If another PC is ingesting, the page polls /api/status and the watcher
                  tries again after ingest.selfElectAfterSeconds. Option A (ingest\Invoke-SchedulerIngest.ps1 on a
                  schedule) can run as well; the same lock keeps them from overlapping.
    scheduledOnly Option A only: watchers never ingest; requests wait for the scheduled job.
  Re-running is safe: a request already in the ledger is never applied twice, and seats are recounted each time.
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible.
#>

Set-StrictMode -Version 2.0
$script:VariantName = 'optionAC_inboxIngest'

function Invoke-InboxIngest {
    param([Parameter(Mandatory)]$Config, [hashtable]$Cache, [int]$LockTimeoutSeconds = 0, [switch]$ForcePublish, [string]$Trigger = 'manual')
    $p = $Config.Paths; $ing = $Config.Settings.ingest; $reg = $Config.Settings.registration
    $h = Enter-FileLock -LockPath (Join-Path $p.Locks 'ingest.lock') -TimeoutSeconds $LockTimeoutSeconds -StaleSeconds ([int]$ing.staleSeconds) `
        -Owner ('ingest {0} {1}' -f $Trigger, [guid]::NewGuid().ToString('N'))
    if ($null -eq $h) { return [pscustomobject]@{ Ran = $false; Files = 0; Rows = 0 } }
    try {
        if ($null -eq $Cache) { $Cache = New-LedgerCache }
        $sch = Get-Schedule -Config $Config
        [void](Update-LedgerCache -Cache $Cache -Path $p.Ledger)
        $tracker = Get-LedgerTracker -Cache $Cache -Schedule $sch
        $known = @{}
        foreach ($row in $Cache.Rows) { $known[[string](Get-Prop $row 'submissionId' '')] = $true }

        $files = @(Get-ChildItem -LiteralPath $p.Inbox -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object Name)
        $subs = New-Object System.Collections.ArrayList
        $replay = New-Object System.Collections.ArrayList
        $rejected = New-Object System.Collections.ArrayList
        foreach ($f in $files) {
            $s = $null
            try { $s = ConvertFrom-JsonText ([IO.File]::ReadAllText($f.FullName, [Text.Encoding]::UTF8)) } catch { }
            $id = [string](Get-Prop $s 'submissionId' '')
            if ($null -eq $s -or $id -notmatch '^[0-9a-f]{32}$') { [void]$rejected.Add(@{ Id = $null; Reason = 'unreadable request file' }); continue }
            $problems = Test-SubmissionShape -Submission $s -MaxSessions ([int]$reg.maxSessionsPerSubmission)
            if ($problems.Count -gt 0) { [void]$rejected.Add(@{ Id = $id; Reason = ($problems -join '; ') }); continue }
            if ($known.ContainsKey($id)) { [void]$replay.Add($s) } else { [void]$subs.Add($s) }
        }

        $r = Resolve-Submissions -Sessions $sch.Sessions -Tracker $tracker -Submissions $subs.ToArray() `
            -CloseMinutesBefore ([int]$reg.closeMinutesBefore) -EnforceRoleEligibility ([bool]$reg.enforceRoleEligibility)
        if ($r.Rows.Count -gt 0) { $tracker = Save-DecidedRows -Cache $Cache -Path $p.Ledger -Schedule $sch -Rows $r.Rows }
        Update-FileLock -Handle $h
        if ($r.Rows.Count -gt 0 -or $ForcePublish -or -not (Test-Path -LiteralPath $p.Snapshot)) {
            [void](Publish-SessionSnapshot -Config $Config -Sessions $sch.Sessions -Tracker $tracker -ScheduleGeneratedUtc $sch.GeneratedUtc)
        }
        foreach ($res in $r.Results) { Write-JsonAtomic -Path (Join-Path $p.Status ($res.submissionId + '.json')) -Object $res }
        # A request already in the ledger (an earlier ingest stopped before moving its file): rebuild its status.
        foreach ($s in $replay) {
            $action = [string](Get-Prop $s 'action' 'Register'); $who = ([string]$s.email).ToLowerInvariant()
            $items = foreach ($k in @($s.sessionKeys)) {
                $u = [string]$k; if ($tracker.Index.UnitOf.ContainsKey($u)) { $u = $tracker.Index.UnitOf[$u] }
                $e = Get-EntryStanding -Tracker $tracker -Unit $u -Email $who
                if ($action -eq 'Cancel') { [pscustomobject]@{ sessionKey = [string]$k; outcome = 'Cancelled'; status = $null; position = 0; reason = '' } }
                elseif ($null -ne $e) { [pscustomobject]@{ sessionKey = [string]$k; outcome = 'Registered'; status = $e.status; position = $e.position; reason = '' } }
                else { [pscustomobject]@{ sessionKey = [string]$k; outcome = 'NotRegistered'; status = $null; position = 0; reason = 'Cancelled later.' } }
            }
            Write-JsonAtomic -Path (Join-Path $p.Status ([string]$s.submissionId + '.json')) -Object ([pscustomobject]@{ submissionId = [string]$s.submissionId; action = $action; state = 'Done'; processedUtc = [DateTime]::UtcNow.ToString('o'); results = @($items) })
        }
        foreach ($x in $rejected) {
            if ($x.Id) { Write-JsonAtomic -Path (Join-Path $p.Status ($x.Id + '.json')) -Object ([pscustomobject]@{ submissionId = $x.Id; state = 'Rejected'; message = $x.Reason; results = @() }) }
        }
        # Files move out only after the ledger and status files are written.
        if ($files.Count -gt 0) {
            $day = Join-Path $p.Processed ((Get-Date).ToString('yyyy-MM-dd'))
            if (-not (Test-Path -LiteralPath $day)) { New-Item -ItemType Directory -Path $day -Force | Out-Null }
            foreach ($f in $files) { Move-Item -LiteralPath $f.FullName -Destination (Join-Path $day $f.Name) -Force -ErrorAction SilentlyContinue }
        }
        if ($files.Count -gt 0) {
            Write-SchedulerLog -Dir $p.Logs -Component 'ingest' -Message ("{0}: {1} files, {2} new, {3} replayed, {4} rejected, {5} ledger rows" -f $Trigger, $files.Count, $subs.Count, $replay.Count, $rejected.Count, $r.Rows.Count)
        }
        return [pscustomobject]@{ Ran = $true; Files = $files.Count; Rows = $r.Rows.Count }
    } catch { if ($null -ne $Cache) { Reset-LedgerCache -Cache $Cache }; throw }
    finally { Exit-FileLock -Handle $h }
}

function Invoke-VariantSubmit {
    # Saves the request as a new inbox file. In hybrid mode the watcher then tries to ingest it right away.
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)]$Submission, [Parameter(Mandatory)][hashtable]$Cache)
    $p = $Config.Paths
    if (-not (Test-Path -LiteralPath $p.Inbox)) { New-Item -ItemType Directory -Path $p.Inbox -Force | Out-Null }
    $name = '{0:yyyyMMddHHmmssfff}_{1}.json' -f [DateTime]::UtcNow, $Submission.submissionId
    $tmp = Join-Path $p.Inbox ($name + '.part')
    [IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject $Submission -Depth 6), $script:Utf8NoBom)
    [IO.File]::Move($tmp, (Join-Path $p.Inbox $name))
    if ([string]$Config.Settings.ingest.mode -ne 'scheduledOnly') {
        $run = Invoke-InboxIngest -Config $Config -Cache $Cache -LockTimeoutSeconds 3 -Trigger 'watcher'
        if ($run.Ran) {
            $st = Read-JsonFile -Path (Join-Path $p.Status ($Submission.submissionId + '.json')) -Attempts 1
            if ($null -ne $st -and $st.state -eq 'Done') { return @{ Code = 200; Body = $st } }
            if ($null -ne $st -and $st.state -eq 'Rejected') { return @{ Code = 400; Body = $st } }
        }
    }
    return @{ Code = 202; Body = [pscustomobject]@{ submissionId = $Submission.submissionId; state = 'Pending' } }
}

function Get-VariantStatus {
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$SubmissionId, [hashtable]$Cache)
    $p = $Config.Paths
    $statusFile = Join-Path $p.Status ($SubmissionId + '.json')
    $st = Read-JsonFile -Path $statusFile -Attempts 1
    if ($null -ne $st) { return $st }
    $waiting = @(Get-ChildItem -LiteralPath $p.Inbox -Filter ('*_' + $SubmissionId + '.json') -File -ErrorAction SilentlyContinue)
    if ($waiting.Count -eq 0) { return [pscustomobject]@{ submissionId = $SubmissionId; state = 'Unknown' } }
    $age = ([DateTime]::UtcNow - $waiting[0].LastWriteTimeUtc).TotalSeconds
    if ([string]$Config.Settings.ingest.mode -ne 'scheduledOnly' -and $age -ge [int]$Config.Settings.ingest.selfElectAfterSeconds) {
        [void](Invoke-InboxIngest -Config $Config -Cache $Cache -LockTimeoutSeconds 0 -Trigger 'status-poll')
        $st = Read-JsonFile -Path $statusFile -Attempts 1
        if ($null -ne $st) { return $st }
    }
    return [pscustomobject]@{ submissionId = $SubmissionId; state = 'Pending' }
}

function Invoke-VariantRepublish {
    param([Parameter(Mandatory)]$Config)
    $run = Invoke-InboxIngest -Config $Config -LockTimeoutSeconds 60 -ForcePublish -Trigger 'republish'
    if (-not $run.Ran) { throw 'Could not get the ingest lock to republish.' }
    return Read-JsonFile -Path $Config.Paths.Snapshot
}

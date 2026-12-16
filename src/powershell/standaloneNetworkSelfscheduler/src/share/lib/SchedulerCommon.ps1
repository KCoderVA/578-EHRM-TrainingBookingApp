# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Shared helpers for the standalone network self-scheduler (launcher, watcher, ingest, developer scripts).
.NOTES
  Version 0.1.0 (scaffold, untested on a VA workstation). Written for Windows PowerShell 5.1 (the default on
  VA machines): no ternary operator, no ConvertFrom-Json -AsHashtable, no PowerShell 7-only syntax.
  Dot-source this file: . "$PSScriptRoot\..\lib\SchedulerCommon.ps1"
#>

Set-StrictMode -Version 2.0

function Read-JsonFile {
    param([Parameter(Mandatory)][string]$Path, $Default = $null)
    if (-not (Test-Path -LiteralPath $Path)) { return $Default }
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) { return $Default }
    return ($raw | ConvertFrom-Json)
}

function Write-JsonAtomic {
    # Readers on the share never see a half-written file: write a temp file next to the target, then rename over it.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Object, [int]$Depth = 8)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $tmp = Join-Path $dir ('.' + [IO.Path]::GetFileName($Path) + '.' + [guid]::NewGuid().ToString('N') + '.tmp')
    $json = $Object | ConvertTo-Json -Depth $Depth
    [IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}

function Get-SchedulerConfig {
    # Reads schedulerConfig.json that sits in <share root>\config and fills in absolute paths.
    param([Parameter(Mandatory)][string]$ShareRoot)
    $cfg = Read-JsonFile -Path (Join-Path $ShareRoot 'config/schedulerConfig.json')
    if ($null -eq $cfg) { throw "schedulerConfig.json not found under $ShareRoot\config" }
    $paths = [ordered]@{
        Root      = $ShareRoot
        Web       = Join-Path $ShareRoot 'web'
        Snapshot  = Join-Path $ShareRoot 'data/snapshots/sessions.json'
        Inbox     = Join-Path $ShareRoot 'data/inbox'
        Status    = Join-Path $ShareRoot 'data/status'
        Users     = Join-Path $ShareRoot 'data/users'
        Ledger    = Join-Path $ShareRoot 'data/registrations.ndjson'
        Processed = Join-Path $ShareRoot 'data/processed'
        Logs      = Join-Path $ShareRoot 'logs'
    }
    return [pscustomobject]@{ Settings = $cfg; Paths = [pscustomobject]$paths }
}

function Get-CurrentUserContext {
    # Facts the page can pre-fill. Everything is best effort: a failed directory lookup must never block the launcher.
    $email = $null; $display = $null
    try {
        $searcher = [ADSISearcher]"(&(objectCategory=user)(samaccountname=$($env:USERNAME)))"
        $hit = $searcher.FindOne()
        if ($null -ne $hit) {
            if ($hit.Properties['mail'].Count -gt 0) { $email = [string]$hit.Properties['mail'][0] }
            if ($hit.Properties['displayname'].Count -gt 0) { $display = [string]$hit.Properties['displayname'][0] }
        }
    } catch { }
    return [pscustomobject]@{
        userName    = $env:USERNAME
        displayName = $display
        email       = $email
        machine     = $env:COMPUTERNAME
        domain      = $env:USERDOMAIN
    }
}

function Test-SubmissionShape {
    # Cheap structural check done by the watcher before it writes anything to the inbox.
    param($Submission)
    $errors = @()
    if ($null -eq $Submission) { return , @('empty submission') }
    foreach ($f in 'email', 'role', 'sessionKeys') {
        if (-not ($Submission.PSObject.Properties.Name -contains $f)) { $errors += "missing $f" }
    }
    if ($errors.Count -eq 0) {
        if ([string]$Submission.email -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') { $errors += 'email is not valid' }
        if (@($Submission.sessionKeys).Count -lt 1) { $errors += 'no sessions selected' }
        if (@($Submission.sessionKeys).Count -gt 40) { $errors += 'too many sessions in one submission' }
    }
    return , @($errors)
}

function Resolve-Submissions {
    <#
      Pure seat logic (no file access, so it can be unit-tested). Seats are never incremented: a session's taken
      count is always the number of Confirmed ledger rows. Submissions are handled in a fixed order (submitted time,
      then id), so the same inputs always give the same outcome.

      -Sessions    objects with sessionKey, seatsMax, seatsHeld (optional)
      -Ledger      existing ledger rows: submissionId, sessionKey, email, status (Confirmed | Waitlisted | Cancelled)
      -Submissions pending submissions: submissionId, submittedUtc, email, name, role, sessionKeys
      Returns the NEW ledger rows only.
    #>
    param([object[]]$Sessions, [object[]]$Ledger, [object[]]$Submissions)

    $max = @{}
    foreach ($s in $Sessions) {
        $held = 0
        if ($s.PSObject.Properties.Name -contains 'seatsHeld' -and $null -ne $s.seatsHeld) { $held = [int]$s.seatsHeld }
        $max[[string]$s.sessionKey] = [int]$s.seatsMax - $held
    }
    $confirmed = @{}
    $active = @{}
    foreach ($row in @($Ledger)) {
        if ($null -eq $row) { continue }
        $k = [string]$row.sessionKey
        if ($row.status -eq 'Confirmed') { $confirmed[$k] = 1 + [int]$confirmed[$k] }
        if ($row.status -in 'Confirmed', 'Waitlisted') { $active[($k + '|' + ([string]$row.email).ToLower())] = $true }
    }

    $new = New-Object System.Collections.ArrayList
    $ordered = @($Submissions) | Sort-Object @{ Expression = { [string]$_.submittedUtc } }, @{ Expression = { [string]$_.submissionId } }
    foreach ($sub in $ordered) {
        foreach ($key in @($sub.sessionKeys)) {
            $key = [string]$key
            $who = ([string]$sub.email).ToLower()
            $status = $null; $reason = ''
            if (-not $max.ContainsKey($key)) { $status = 'Rejected'; $reason = 'Unknown session' }
            elseif ($active.ContainsKey($key + '|' + $who)) { $status = 'Duplicate'; $reason = 'Already registered for this session' }
            elseif ([int]$confirmed[$key] -lt $max[$key]) { $status = 'Confirmed'; $confirmed[$key] = 1 + [int]$confirmed[$key]; $active[$key + '|' + $who] = $true }
            else { $status = 'Waitlisted'; $reason = 'Session is full'; $active[$key + '|' + $who] = $true }
            [void]$new.Add([pscustomobject]@{
                submissionId = [string]$sub.submissionId
                submittedUtc = [string]$sub.submittedUtc
                sessionKey   = $key
                email        = [string]$sub.email
                name         = [string]$sub.name
                role         = [string]$sub.role
                status       = $status
                reason       = $reason
            })
        }
    }
    return , @($new)
}

function Get-SeatSummary {
    # Counts per session from the whole ledger (the only way seat numbers are ever produced).
    param([object[]]$Sessions, [object[]]$Ledger)
    $out = foreach ($s in $Sessions) {
        $k = [string]$s.sessionKey
        $rows = @(@($Ledger) | Where-Object { $_ -and $_.sessionKey -eq $k })
        $taken = @($rows | Where-Object { $_.status -eq 'Confirmed' }).Count
        $wait = @($rows | Where-Object { $_.status -eq 'Waitlisted' }).Count
        $held = 0
        if ($s.PSObject.Properties.Name -contains 'seatsHeld' -and $null -ne $s.seatsHeld) { $held = [int]$s.seatsHeld }
        $avail = [Math]::Max(0, [int]$s.seatsMax - $held - $taken)
        [pscustomobject]@{
            sessionKey = $k; seatsMax = [int]$s.seatsMax; seatsTaken = $taken; seatsAvailable = $avail; seatsWaitlisted = $wait
            status = $(if ($avail -le 0) { 'Full' } elseif ($avail -le 3) { 'Almost full' } else { 'Open' })
        }
    }
    return , @($out)
}

function Write-SchedulerLog {
    param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$Message, [string]$Component = 'scheduler')
    try {
        if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
        $line = '{0:o} [{1}] {2}' -f (Get-Date).ToUniversalTime(), $Component, $Message
        # One log file per machine per day: no two writers ever share a file.
        $file = Join-Path $Dir ('{0}_{1:yyyyMMdd}.log' -f $env:COMPUTERNAME, (Get-Date))
        Add-Content -LiteralPath $file -Value $line -Encoding UTF8
    } catch { }
}

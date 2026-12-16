# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Shared helpers for the standalone network self-scheduler. This file is byte-identical in every variant
  (tests/Invoke-SelfTests.ps1 checks it), so an A/B comparison only differs in how writes are coordinated.
.DESCRIPTION
  Seat model (ADR-002): the ledger (data\registrations.ndjson) is an append-only list of Register and Cancel
  events. Nobody stores "Confirmed" or a seat count. For every class (a multi-day class counts as one unit) the
  people whose latest event is Register are lined up in ledger order; the first (seatsMax - seatsHeld) are
  Confirmed and the rest are Waitlisted. A cancellation therefore promotes the next person automatically, and the
  numbers can always be rebuilt from the ledger.
.NOTES
  Version 0.3.0. Written for Windows PowerShell 5.1 (the default on VA machines): no ternary or null-coalescing
  operators, no ConvertFrom-Json -AsHashtable, JSON always written with -InputObject so 1-item arrays stay arrays.
  Dot-source this file: . (Join-Path $PSScriptRoot '../lib/SchedulerCommon.ps1')
#>

Set-StrictMode -Version 2.0

$script:SchedulerLibVersion = '0.3.0'
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
if (-not (Test-Path variable:script:ClockOffsets)) { $script:ClockOffsets = @{} }
if (-not (Test-Path variable:script:ScheduleCache)) { $script:ScheduleCache = $null }

function Get-Prop {
    # Strict-mode-safe property read (a missing property returns $Default instead of throwing).
    param($Object, [Parameter(Mandatory)][string]$Name, $Default = $null)
    if ($null -eq $Object) { return $Default }
    if ($Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name) -and $null -ne $Object[$Name]) { return $Object[$Name] }
        return $Default
    }
    $p = $Object.PSObject.Properties[$Name]
    if ($null -eq $p -or $null -eq $p.Value) { return $Default }
    return $p.Value
}

# PowerShell 7 turns ISO date strings into DateTime objects when it parses JSON (5.1 keeps them as text), and
# [string] of a DateTime is culture-formatted. Timestamps here are opaque ISO text: 7.5+ is asked to keep strings,
# and ConvertTo-IsoText normalizes anything that still arrives as a DateTime (7.0-7.4).
$script:JsonDateKind = $false
try { $script:JsonDateKind = (Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind') } catch { }

function ConvertFrom-JsonText {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    if ($script:JsonDateKind) { $opt = @{ DateKind = 'String' }; return , (ConvertFrom-Json -InputObject $Text @opt) }
    return , (ConvertFrom-Json -InputObject $Text)
}

function ConvertTo-IsoText {
    param($Value)
    if ($null -eq $Value) { return '' }
    if ($Value -is [datetime]) { return $Value.ToUniversalTime().ToString('o') }
    return [string]$Value
}

function Read-JsonFile {
    # Retries briefly because a reader can arrive in the instant a writer swaps the file in.
    param([Parameter(Mandatory)][string]$Path, $Default = $null, [int]$Attempts = 4)
    for ($i = 1; $i -le $Attempts; $i++) {
        try {
            if (-not (Test-Path -LiteralPath $Path)) {
                if ($i -lt $Attempts) { Start-Sleep -Milliseconds 75; continue }
                return $Default
            }
            $raw = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
            if ([string]::IsNullOrWhiteSpace($raw)) { return $Default }
            $obj = ConvertFrom-JsonText $raw
            return , $obj
        } catch {
            if ($i -ge $Attempts) { throw }
            Start-Sleep -Milliseconds 75
        }
    }
    return $Default
}

function Write-JsonAtomic {
    # Readers never see a half-written file: write a temp file next to the target, then swap it in.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyCollection()]$Object, [int]$Depth = 10)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $tmp = Join-Path $dir ('.' + [IO.Path]::GetFileName($Path) + '.' + [guid]::NewGuid().ToString('N') + '.tmp')
    $json = ConvertTo-Json -InputObject $Object -Depth $Depth
    [IO.File]::WriteAllText($tmp, $json, $script:Utf8NoBom)
    $swapped = $false
    if (Test-Path -LiteralPath $Path) {
        try { [IO.File]::Replace($tmp, $Path, [NullString]::Value); $swapped = $true } catch { $swapped = $false }
    }
    if (-not $swapped) { Move-Item -LiteralPath $tmp -Destination $Path -Force }
}

function Get-SchedulerConfig {
    # Reads <share root>\config\schedulerConfig.json, fills in defaults and absolute paths.
    param([Parameter(Mandatory)][string]$ShareRoot)
    $cfg = Read-JsonFile -Path (Join-Path $ShareRoot 'config/schedulerConfig.json')
    if ($null -eq $cfg) { throw "schedulerConfig.json not found under $ShareRoot\config" }
    $defaults = @{
        softLock     = [ordered]@{ timeoutSeconds = 90; staleSeconds = 30; maxHoldSeconds = 10; retryMinMs = 150; retryMaxMs = 400; ticketRefreshSeconds = 5 }
        ingest       = [ordered]@{ mode = 'hybrid'; intervalSeconds = 60; selfElectAfterSeconds = 10; staleSeconds = 60 }
        registration = [ordered]@{ closeMinutesBefore = 0; enforceRoleEligibility = $true; maxSessionsPerSubmission = 12; allowRegisterOthers = $false }
        page         = [ordered]@{ title = 'EHRM Training Scheduler'; supportContact = ''; pollStatusSeconds = 3; heartbeatSeconds = 60 }
    }
    foreach ($block in $defaults.Keys) {
        $have = Get-Prop $cfg $block
        if ($null -eq $have) { $cfg | Add-Member -NotePropertyName $block -NotePropertyValue ([pscustomobject]$defaults[$block]) -Force; continue }
        foreach ($k in $defaults[$block].Keys) {
            if ($null -eq (Get-Prop $have $k)) { $have | Add-Member -NotePropertyName $k -NotePropertyValue $defaults[$block][$k] -Force }
        }
    }
    $paths = [ordered]@{
        Root      = $ShareRoot
        Web       = Join-Path $ShareRoot 'web'
        Schedule  = Join-Path $ShareRoot 'data/schedule.json'
        Snapshot  = Join-Path $ShareRoot 'data/snapshots/sessions.json'
        Ledger    = Join-Path $ShareRoot 'data/registrations.ndjson'
        Locks     = Join-Path $ShareRoot 'data/locks'
        Inbox     = Join-Path $ShareRoot 'data/inbox'
        Status    = Join-Path $ShareRoot 'data/status'
        Processed = Join-Path $ShareRoot 'data/processed'
        Archive   = Join-Path $ShareRoot 'data/archive'
        Logs      = Join-Path $ShareRoot 'logs'
    }
    return [pscustomobject]@{ Settings = $cfg; Paths = [pscustomobject]$paths; Variant = [string](Get-Prop $cfg 'variant' 'unknown') }
}

function Get-CurrentUserContext {
    # Facts the page can pre-fill. Best effort: a failed directory lookup must never block the launcher.
    $email = $null; $display = $null
    try {
        $searcher = [ADSISearcher]"(&(objectCategory=user)(samaccountname=$($env:USERNAME)))"
        $hit = $searcher.FindOne()
        if ($null -ne $hit) {
            if ($hit.Properties['mail'].Count -gt 0) { $email = [string]$hit.Properties['mail'][0] }
            if ($hit.Properties['displayname'].Count -gt 0) { $display = [string]$hit.Properties['displayname'][0] }
        }
    } catch { }
    $user = $env:USERNAME
    if ([string]::IsNullOrEmpty($user)) { $user = $env:USER }
    $machine = $env:COMPUTERNAME
    if ([string]::IsNullOrEmpty($machine)) { $machine = [Environment]::MachineName }
    return [pscustomobject]@{ userName = $user; displayName = $display; email = $email; machine = $machine; domain = $env:USERDOMAIN }
}

function Test-SubmissionShape {
    # Cheap structural check done by the watcher before anything is written.
    param($Submission, [int]$MaxSessions = 12)
    $errors = @()
    if ($null -eq $Submission) { return , @('empty submission') }
    foreach ($f in 'email', 'sessionKeys') { if ($null -eq (Get-Prop $Submission $f)) { $errors += "missing $f" } }
    $action = [string](Get-Prop $Submission 'action' 'Register')
    if ($action -notin 'Register', 'Cancel') { $errors += 'action must be Register or Cancel' }
    if ($action -eq 'Register' -and [string]::IsNullOrWhiteSpace([string](Get-Prop $Submission 'role' ''))) { $errors += 'missing role' }
    if ($errors.Count -eq 0) {
        if ([string]$Submission.email -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') { $errors += 'email is not valid' }
        $keys = @($Submission.sessionKeys)
        if ($keys.Count -lt 1) { $errors += 'no sessions selected' }
        if ($keys.Count -gt $MaxSessions) { $errors += "too many sessions in one submission (max $MaxSessions)" }
        foreach ($k in $keys) { if ([string]$k -notmatch '^.{1,300}$') { $errors += 'invalid session key' ; break } }
    }
    return , @($errors)
}

# ---------------------------------------------------------------- ledger I/O

function ConvertTo-LedgerLine {
    param([Parameter(Mandatory)]$Row)
    return (ConvertTo-Json -InputObject $Row -Compress -Depth 4)
}

function ConvertFrom-LedgerText {
    # Parses many NDJSON lines quickly (a few JSON calls instead of one per line); a bad line is skipped and counted.
    param([string[]]$Lines, [ref]$BadLines)
    $out = New-Object System.Collections.ArrayList
    $clean = @($Lines | Where-Object { $_ -and $_.Trim() })
    for ($i = 0; $i -lt $clean.Count; $i += 500) {
        $chunk = $clean[$i..([Math]::Min($i + 499, $clean.Count - 1))]
        try {
            $parsed = ConvertFrom-JsonText ('[' + ($chunk -join ',') + ']')
            foreach ($r in @($parsed)) { [void]$out.Add($r) }
        } catch {
            foreach ($l in $chunk) {
                try { [void]$out.Add((ConvertFrom-JsonText $l)) } catch { if ($BadLines) { $BadLines.Value++ } }
            }
        }
    }
    return , $out
}

function New-LedgerCache { return @{ Offset = [long]0; Tail = $null; Rows = (New-Object System.Collections.ArrayList); BadLines = 0; Path = $null; Tracker = $null } }

function Reset-LedgerCache {
    # Forget everything (next Update-LedgerCache re-reads the whole file). Used after a failed write.
    param([Parameter(Mandatory)][hashtable]$Cache)
    $Cache.Offset = [long]0; $Cache.Tail = $null; $Cache.Rows.Clear(); $Cache.BadLines = 0; $Cache.Tracker = $null
}

function Update-LedgerCache {
    <#
      Reads only the bytes appended since the last call (the ledger is append-only), so a watcher holding the lock
      parses a handful of new rows instead of the whole file. A trailing line without its newline (a writer still
      writing, or one that crashed) is left for next time. If the file shrank or its earlier bytes changed (an admin
      restored a backup), the cache is rebuilt from scratch.
    #>
    param([Parameter(Mandatory)][hashtable]$Cache, [Parameter(Mandatory)][string]$Path)
    if ($Cache.Path -ne $Path) { Reset-LedgerCache -Cache $Cache; $Cache.Path = $Path }
    if (-not (Test-Path -LiteralPath $Path)) { if ($Cache.Offset -gt 0 -or $Cache.Rows.Count -gt 0) { Reset-LedgerCache -Cache $Cache }; return $Cache }
    $fs = $null
    for ($try = 1; $try -le 5 -and $null -eq $fs; $try++) {
        try { $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete) }
        catch { if ($try -eq 5) { throw }; Start-Sleep -Milliseconds 100 }
    }
    try {
        $len = $fs.Length
        $reset = $len -lt $Cache.Offset
        if (-not $reset -and $Cache.Offset -gt 0 -and $null -ne $Cache.Tail) {
            $n = $Cache.Tail.Length
            $buf = New-Object byte[] $n
            [void]$fs.Seek($Cache.Offset - $n, [IO.SeekOrigin]::Begin)
            $read = 0; while ($read -lt $n) { $r = $fs.Read($buf, $read, $n - $read); if ($r -le 0) { break }; $read += $r }
            for ($i = 0; $i -lt $n; $i++) { if ($buf[$i] -ne $Cache.Tail[$i]) { $reset = $true; break } }
        }
        if ($reset) { Reset-LedgerCache -Cache $Cache }
        if ($len -eq $Cache.Offset) { return $Cache }
        $count = [int]($len - $Cache.Offset)
        $bytes = New-Object byte[] $count
        [void]$fs.Seek($Cache.Offset, [IO.SeekOrigin]::Begin)
        $read = 0; while ($read -lt $count) { $r = $fs.Read($bytes, $read, $count - $read); if ($r -le 0) { break }; $read += $r }
        $lastNl = [Array]::LastIndexOf($bytes, [byte]10, $read - 1)
        if ($lastNl -lt 0) { return $Cache }
        $text = [Text.Encoding]::UTF8.GetString($bytes, 0, $lastNl + 1)
        if ($Cache.Offset -eq 0 -and $text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
        $bad = 0
        $rows = ConvertFrom-LedgerText -Lines ($text -split "`r?`n") -BadLines ([ref]$bad)
        foreach ($row in $rows) { [void]$Cache.Rows.Add($row) }
        $Cache.BadLines += $bad
        # Rows this process already applied itself (it appended them while holding the lock) are not applied twice.
        if ($null -ne $Cache.Tracker -and $Cache.Rows.Count -gt $Cache.Tracker.Applied) { Add-TrackerRows -Tracker $Cache.Tracker -Rows $Cache.Rows -From $Cache.Tracker.Applied }
        $Cache.Offset = $Cache.Offset + $lastNl + 1
        $tailLen = [Math]::Min(32, $lastNl + 1)
        $Cache.Tail = New-Object byte[] $tailLen
        [Array]::Copy($bytes, $lastNl + 1 - $tailLen, $Cache.Tail, 0, $tailLen)
    } finally { $fs.Dispose() }
    return $Cache
}

function Read-Ledger {
    # Whole-ledger read (fresh cache). Returns the rows; -BadLines reports skipped corrupt lines.
    param([Parameter(Mandatory)][string]$Path, [ref]$BadLines)
    $c = Update-LedgerCache -Cache (New-LedgerCache) -Path $Path
    if ($BadLines) { $BadLines.Value = $c.BadLines }
    return , @($c.Rows.ToArray())
}

function Add-LedgerLines {
    # Append-only. If a previous writer crashed mid-line, a newline is added first so its fragment cannot merge
    # with the new rows. Flushed before returning.
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string[]]$Lines)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $fs = [IO.File]::Open($Path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::Read)
    try {
        $prefix = ''
        if ($fs.Length -gt 0) {
            [void]$fs.Seek(-1, [IO.SeekOrigin]::End)
            if ($fs.ReadByte() -ne 10) { $prefix = "`n" }
        }
        [void]$fs.Seek(0, [IO.SeekOrigin]::End)
        $bytes = $script:Utf8NoBom.GetBytes($prefix + (($Lines | ForEach-Object { $_ + "`n" }) -join ''))
        $fs.Write($bytes, 0, $bytes.Length)
        $fs.Flush($true)
    } finally { $fs.Dispose() }
}

# ---------------------------------------------------------------- seat model (unit-tested)

function Get-SessionIndex {
    # sessionKey -> session, sessionKey -> unitKey, unitKey -> member keys, unitKey -> capacity.
    param([object[]]$Sessions)
    $byKey = @{}; $unitOf = @{}; $members = @{}; $cap = @{}
    foreach ($s in @($Sessions)) {
        if ($null -eq $s) { continue }
        $k = [string]$s.sessionKey
        $u = [string](Get-Prop $s 'unitKey' $k)
        if ([string]::IsNullOrEmpty($u)) { $u = $k }
        $byKey[$k] = $s; $unitOf[$k] = $u
        if (-not $members.ContainsKey($u)) { $members[$u] = New-Object System.Collections.ArrayList }
        [void]$members[$u].Add($k)
        $c = [Math]::Max(0, [int](Get-Prop $s 'seatsMax' 0) - [int](Get-Prop $s 'seatsHeld' 0))
        if (-not $cap.ContainsKey($u) -or $c -lt $cap[$u]) { $cap[$u] = $c }
    }
    return @{ ByKey = $byKey; UnitOf = $unitOf; Members = $members; Cap = $cap }
}

function New-RegistrationTracker {
    <#
      In-memory replay of the ledger that can be extended row by row (so a watcher never replays the whole ledger
      while it holds the lock). Active[unit|email] = entry; ByUnit[unit][id] and ByEmail[email][id] index the same
      entries. Applied = number of ledger rows applied; an entry's seq is the ledger position of its Register row.
    #>
    param([Parameter(Mandatory)][hashtable]$Index, [string]$Stamp = '')
    return @{ Index = $Index; Active = @{}; ByUnit = @{}; ByEmail = @{}; Applied = 0; Stamp = $Stamp }
}

function Add-TrackerRows {
    # Applies $Rows[$From..] in order. Strict mode is off here only for speed and to tolerate odd rows.
    param([Parameter(Mandatory)][hashtable]$Tracker, $Rows, [int]$From = 0)
    Set-StrictMode -Off
    if ($null -eq $Rows) { return }
    $unitOf = $Tracker.Index.UnitOf; $active = $Tracker.Active; $byUnit = $Tracker.ByUnit; $byEmail = $Tracker.ByEmail
    for ($i = $From; $i -lt $Rows.Count; $i++) {
        $row = $Rows[$i]
        $Tracker.Applied++
        if ($null -eq $row) { continue }
        $k = [string]$row.sessionKey
        $u = $unitOf[$k]; if ($null -eq $u) { $u = $k }
        $email = ([string]$row.email).ToLowerInvariant()
        $id = $u + '|' + $email
        $action = [string]$row.action
        if ($action -eq 'Cancel') {
            if ($active.ContainsKey($id)) { $active.Remove($id); $byUnit[$u].Remove($id); $byEmail[$email].Remove($id) }
        } elseif (-not $active.ContainsKey($id)) {
            $e = @{ unit = $u; email = $email; name = [string]$row.name; role = [string]$row.role; seq = $Tracker.Applied; submissionId = [string]$row.submissionId; status = $null; position = 0 }
            $active[$id] = $e
            $m = $byUnit[$u]; if ($null -eq $m) { $m = @{}; $byUnit[$u] = $m }; $m[$id] = $e
            $m = $byEmail[$email]; if ($null -eq $m) { $m = @{}; $byEmail[$email] = $m }; $m[$id] = $e
        }
    }
}

function Get-RegistrationState {
    # Full replay of a ledger (used by tests and one-off tools). Returns a tracker.
    param([object[]]$Sessions, [object[]]$Ledger, $Index)
    if ($null -eq $Index) { $Index = Get-SessionIndex -Sessions $Sessions }
    $t = New-RegistrationTracker -Index $Index
    Add-TrackerRows -Tracker $t -Rows @($Ledger)
    return $t
}

function Get-LedgerTracker {
    # The cache's tracker, rebuilt only when the schedule changes (a new schedule can change units and capacity).
    param([Parameter(Mandatory)][hashtable]$Cache, [Parameter(Mandatory)]$Schedule)
    $stamp = [string]$Schedule.Stamp
    if ($null -eq $Cache.Tracker -or $Cache.Tracker.Stamp -ne $stamp) {
        $t = New-RegistrationTracker -Index (Get-SessionIndex -Sessions $Schedule.Sessions) -Stamp $stamp
        Add-TrackerRows -Tracker $t -Rows $Cache.Rows
        $Cache.Tracker = $t
    }
    return $Cache.Tracker
}

function Get-UnitStanding {
    # One class's people in line order with status (Confirmed / Waitlisted) and waitlist position.
    param([Parameter(Mandatory)][hashtable]$Tracker, [Parameter(Mandatory)][string]$Unit)
    $m = $Tracker.ByUnit[$Unit]
    if ($null -eq $m -or $m.Count -eq 0) { return , @() }
    # SortedDictionary keyed by ledger position (unique). [Array]::Sort(keys, items) is avoided on purpose:
    # PowerShell may pass it a converted copy of the items array, which then stays unsorted.
    $byseq = New-Object 'System.Collections.Generic.SortedDictionary[int,object]'
    foreach ($e in $m.Values) { $byseq[[int]$e.seq] = $e }
    $entries = New-Object object[] $byseq.Count; $byseq.Values.CopyTo($entries, 0)
    $cap = 0; if ($Tracker.Index.Cap.ContainsKey($Unit)) { $cap = [int]$Tracker.Index.Cap[$Unit] }
    for ($i = 0; $i -lt $entries.Length; $i++) {
        if ($i -lt $cap) { $entries[$i].status = 'Confirmed'; $entries[$i].position = 0 }
        else { $entries[$i].status = 'Waitlisted'; $entries[$i].position = $i - $cap + 1 }
    }
    return , $entries
}

function Get-EntryStanding {
    param([Parameter(Mandatory)][hashtable]$Tracker, [Parameter(Mandatory)][string]$Unit, [Parameter(Mandatory)][string]$Email)
    $id = $Unit + '|' + $Email.ToLowerInvariant()
    if (-not $Tracker.Active.ContainsKey($id)) { return $null }
    [void](Get-UnitStanding -Tracker $Tracker -Unit $Unit)
    return $Tracker.Active[$id]
}

function Get-SessionStartLocal {
    param($Session)
    try {
        return [datetime]::ParseExact(([string]$Session.date + ' ' + [string]$Session.start), 'yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture)
    } catch { return $null }
}

function Resolve-Submissions {
    <#
      Decision logic (no file access). Turns submissions into new ledger rows plus a result per requested class.
        -Sessions    schedule sessions (sessionKey, unitKey, seatsMax, seatsHeld, active, date, start, eligibleRoles)
        -Ledger      existing ledger rows (ignored when -Tracker is given)
        -Tracker     a tracker already holding the ledger (fast path). It is updated with the new rows, so the
                     caller must append those rows or reset its cache.
        -Submissions submissionId, submittedUtc, action (Register|Cancel), email, name, role, sessionKeys
        -Now         local time used for the registration cut-off (tests pass a fixed time)
      Submissions are handled in a fixed order (submittedUtc, then submissionId). Registering for any day of a
      multi-day class registers every day. Returns @{ Rows; Results; Tracker }.
    #>
    param([object[]]$Sessions, [object[]]$Ledger, [object[]]$Submissions, $Tracker, [datetime]$Now = (Get-Date),
          [int]$CloseMinutesBefore = 0, [bool]$EnforceRoleEligibility = $true, [string]$RecordedUtc = '')
    if (-not $RecordedUtc) { $RecordedUtc = [DateTime]::UtcNow.ToString('o') }
    if ($null -eq $Tracker) { $Tracker = Get-RegistrationState -Sessions $Sessions -Ledger $Ledger }
    $idx = $Tracker.Index
    $rows = New-Object System.Collections.ArrayList
    $pending = New-Object System.Collections.ArrayList
    $ordered = @($Submissions | Where-Object { $_ }) | Sort-Object @{ Expression = { ConvertTo-IsoText (Get-Prop $_ 'submittedUtc' '') } }, @{ Expression = { [string]$_.submissionId } }
    foreach ($sub in $ordered) {
        $action = [string](Get-Prop $sub 'action' 'Register')
        $email = ([string]$sub.email).Trim()
        $who = $email.ToLowerInvariant()
        $role = [string](Get-Prop $sub 'role' '')
        $items = New-Object System.Collections.ArrayList
        $doneUnits = @{}
        foreach ($key in @($sub.sessionKeys)) {
            $key = [string]$key
            $item = [ordered]@{ sessionKey = $key; outcome = $null; status = $null; position = 0; reason = '' }
            $s = $null; if ($idx.ByKey.ContainsKey($key)) { $s = $idx.ByKey[$key] }
            if ($null -eq $s) { $item.outcome = 'Rejected'; $item.reason = 'This class session is not on the schedule.'; [void]$items.Add($item); continue }
            $u = $idx.UnitOf[$key]
            $start = Get-SessionStartLocal $s
            $closed = -not [bool](Get-Prop $s 'active' $true)
            $late = ($null -ne $start) -and ($Now -ge $start.AddMinutes(-$CloseMinutesBefore))
            $eligible = @(Get-Prop $s 'eligibleRoles' @())
            if ($closed) { $item.outcome = 'Rejected'; $item.reason = 'This class session is closed.' }
            elseif ($late) { $item.outcome = 'Rejected'; $item.reason = 'This class session has already started or closed for changes.' }
            elseif ($action -eq 'Register' -and $EnforceRoleEligibility -and $eligible.Count -gt 0 -and -not ($eligible -contains $role)) {
                $item.outcome = 'Rejected'; $item.reason = "This class is not offered to the role '$role'."
            } elseif ($doneUnits.ContainsKey($u)) { $item.outcome = $doneUnits[$u] }
            else {
                $isActive = $Tracker.Active.ContainsKey($u + '|' + $who)
                if (($action -eq 'Register' -and $isActive) -or ($action -eq 'Cancel' -and -not $isActive)) {
                    if ($action -eq 'Register') { $item.outcome = 'AlreadyRegistered' } else { $item.outcome = 'NotRegistered' }
                } else {
                    $new = foreach ($mk in $idx.Members[$u]) {
                        [pscustomobject][ordered]@{ v = 2; action = $action; submissionId = [string]$sub.submissionId
                            submittedUtc = (ConvertTo-IsoText (Get-Prop $sub 'submittedUtc' '')); recordedUtc = $RecordedUtc; sessionKey = [string]$mk
                            email = $email; name = [string](Get-Prop $sub 'name' ''); role = $role
                            submittedBy = [string](Get-Prop $sub 'userName' ''); machine = [string](Get-Prop $sub 'machine' '') }
                    }
                    $new = @($new)
                    Add-TrackerRows -Tracker $Tracker -Rows $new
                    foreach ($n in $new) { [void]$rows.Add($n) }
                    if ($action -eq 'Register') { $item.outcome = 'Registered' } else { $item.outcome = 'Cancelled' }
                }
                $doneUnits[$u] = $item.outcome
            }
            [void]$items.Add($item)
        }
        [void]$pending.Add(@{ sub = $sub; who = $who; action = $action; items = $items })
    }
    # Final standing after the new rows, so results show Confirmed or Waitlisted (and the waitlist position).
    $results = foreach ($p in $pending) {
        foreach ($item in $p.items) {
            if ($item.outcome -in 'Registered', 'AlreadyRegistered') {
                $e = Get-EntryStanding -Tracker $Tracker -Unit $idx.UnitOf[$item.sessionKey] -Email $p.who
                if ($null -ne $e) { $item.status = $e.status; $item.position = $e.position }
            }
        }
        [pscustomobject][ordered]@{ submissionId = [string]$p.sub.submissionId; action = $p.action; state = 'Done'
                                     processedUtc = $RecordedUtc; results = @($p.items | ForEach-Object { [pscustomobject]$_ }) }
    }
    return @{ Rows = @($rows.ToArray()); Results = @($results); Tracker = $Tracker }
}

function Get-SeatSummary {
    # Seat numbers per session, always derived from the ledger. A multi-day class reports the same numbers on every day.
    param([object[]]$Sessions, [object[]]$Ledger, $Tracker)
    if ($null -eq $Tracker) { $Tracker = Get-RegistrationState -Sessions $Sessions -Ledger $Ledger }
    $out = foreach ($s in @($Sessions)) {
        $k = [string]$s.sessionKey
        $u = $Tracker.Index.UnitOf[$k]; if ($null -eq $u) { $u = $k }
        $max = [int](Get-Prop $s 'seatsMax' 0); $held = [int](Get-Prop $s 'seatsHeld' 0)
        $cap = 0; if ($Tracker.Index.Cap.ContainsKey($u)) { $cap = [int]$Tracker.Index.Cap[$u] }
        $n = 0; if ($Tracker.ByUnit.ContainsKey($u)) { $n = $Tracker.ByUnit[$u].Count }
        $taken = [Math]::Min($n, $cap); $wait = $n - $taken
        $avail = [Math]::Max(0, $cap - $taken)
        $status = 'Open'
        if (-not [bool](Get-Prop $s 'active' $true)) { $status = 'Closed' }
        elseif ($avail -le 0) { $status = 'Full' }
        elseif ($avail -le 3) { $status = 'Almost full' }
        [pscustomobject][ordered]@{ sessionKey = $k; unitKey = $u; seatsMax = $max; seatsHeld = $held; seatsTaken = $taken
                                    seatsAvailable = $avail; seatsWaitlisted = $wait; status = $status; teamsLink = [string](Get-Prop $s 'teamsLink' '') }
    }
    return , @($out)
}

function Get-UserRegistrations {
    # The classes one person is currently Confirmed or Waitlisted for (one entry per class, with every day's key).
    param([object[]]$Sessions, [object[]]$Ledger, [string]$Email, $Tracker)
    if ([string]::IsNullOrWhiteSpace($Email)) { return , @() }
    if ($null -eq $Tracker) { $Tracker = Get-RegistrationState -Sessions $Sessions -Ledger $Ledger }
    $who = $Email.ToLowerInvariant()
    $m = $Tracker.ByEmail[$who]
    if ($null -eq $m -or $m.Count -eq 0) { return , @() }
    $out = foreach ($e in @($m.Values | Sort-Object { $_.seq })) {
        [void](Get-UnitStanding -Tracker $Tracker -Unit $e.unit)
        $keys = @($e.unit)
        if ($Tracker.Index.Members.ContainsKey($e.unit)) { $keys = @($Tracker.Index.Members[$e.unit].ToArray()) }
        [pscustomobject][ordered]@{ unitKey = $e.unit; sessionKeys = $keys; status = $e.status; position = $e.position; role = $e.role }
    }
    return , @($out)
}

function Publish-SessionSnapshot {
    # Writes data\snapshots\sessions.json (what every page reads). Callers hold the variant's write lock.
    param([Parameter(Mandatory)]$Config, [object[]]$Sessions, [object[]]$Ledger, $Tracker, [string]$ScheduleGeneratedUtc = '')
    if ($null -eq $Tracker) { $Tracker = Get-RegistrationState -Sessions $Sessions -Ledger $Ledger }
    $summary = Get-SeatSummary -Sessions $Sessions -Tracker $Tracker
    $snap = [pscustomobject][ordered]@{
        schemaVersion = 2; generatedUtc = [DateTime]::UtcNow.ToString('o'); scheduleGeneratedUtc = $ScheduleGeneratedUtc
        variant = $Config.Variant; ledgerRows = $Tracker.Applied; sessions = $summary
    }
    Write-JsonAtomic -Path $Config.Paths.Snapshot -Object $snap -Depth 6
    return $snap
}

function Save-DecidedRows {
    <#
      Appends rows that Resolve-Submissions already applied to the cache's tracker, re-reads the new bytes, and
      checks the tracker and the file agree (they always do while the write lock is held). If anything is off, or
      the append fails, the cache is rebuilt from the file so no phantom rows survive. Returns the tracker.
    #>
    param([Parameter(Mandatory)][hashtable]$Cache, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Schedule, [object[]]$Rows)
    try {
        if (@($Rows).Count -gt 0) { Add-LedgerLines -Path $Path -Lines @($Rows | ForEach-Object { ConvertTo-LedgerLine $_ }) }
        [void](Update-LedgerCache -Cache $Cache -Path $Path)
    } catch { Reset-LedgerCache -Cache $Cache; throw }
    if ($null -eq $Cache.Tracker -or $Cache.Tracker.Applied -ne $Cache.Rows.Count) {
        Reset-LedgerCache -Cache $Cache
        [void](Update-LedgerCache -Cache $Cache -Path $Path)
    }
    return (Get-LedgerTracker -Cache $Cache -Schedule $Schedule)
}

function Invoke-SchedulerWarmup {
    # Loads the schedule and ledger and runs the decision code once on throwaway data, so a user's first submit
    # does not pay PowerShell's first-run costs while it holds the shared write lock. Never throws.
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][hashtable]$Cache)
    try {
        $sch = Get-Schedule -Config $Config
        [void](Update-LedgerCache -Cache $Cache -Path $Config.Paths.Ledger)
        $t = Get-LedgerTracker -Cache $Cache -Schedule $sch
        $fake = @([pscustomobject]@{ sessionKey = 'warmup'; unitKey = 'warmup'; seatsMax = 1; seatsHeld = 0; active = $true; date = '2099-01-01'; start = '08:00'; eligibleRoles = @() })
        $r = Resolve-Submissions -Sessions $fake -Ledger @() -Submissions @([pscustomobject]@{ submissionId = ('0' * 32); submittedUtc = ''; action = 'Register'; email = 'warm@up.test'; name = ''; role = 'x'; sessionKeys = @('warmup') })
        [void](ConvertTo-Json -InputObject (Get-SeatSummary -Sessions $fake -Tracker $r.Tracker) -Depth 4 -Compress)
        # Exercise the file-writing paths on a local temp file (never the share).
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ('schedWarm_' + [guid]::NewGuid().ToString('N'))
        Add-LedgerLines -Path ($tmp + '.ndjson') -Lines @(ConvertTo-LedgerLine $r.Rows[0])
        $c2 = Update-LedgerCache -Cache (New-LedgerCache) -Path ($tmp + '.ndjson')
        Write-JsonAtomic -Path ($tmp + '.json') -Object ([pscustomobject]@{ rows = $c2.Rows.Count }); Write-JsonAtomic -Path ($tmp + '.json') -Object @()
        [void](Get-EntryStanding -Tracker $r.Tracker -Unit 'warmup' -Email 'warm@up.test')
        Remove-Item -LiteralPath ($tmp + '.ndjson'), ($tmp + '.json') -Force -ErrorAction SilentlyContinue
        [void](Get-SeatSummary -Sessions $sch.Sessions -Tracker $t)
        [void](Get-ShareClockOffset -Dir $Config.Paths.Locks)
    } catch { Write-SchedulerLog -Dir $Config.Paths.Logs -Component 'warmup' -Message $_.Exception.Message }
}

function Get-Schedule {
    # data\schedule.json (written by the developer seeding tool), re-read only when the file changes.
    # Returns @{ Sessions; GeneratedUtc; Stamp }.
    param([Parameter(Mandatory)]$Config)
    $path = $Config.Paths.Schedule
    if (-not (Test-Path -LiteralPath $path)) { throw "No schedule at $path. Run scripts/data/New-ScheduleFromPage.ps1 first." }
    $fi = Get-Item -LiteralPath $path
    $key = '{0}|{1}|{2}' -f $path, $fi.LastWriteTimeUtc.Ticks, $fi.Length
    if ($null -ne $script:ScheduleCache -and $script:ScheduleCache.Key -eq $key) { return $script:ScheduleCache.Value }
    $sch = Read-JsonFile -Path $path
    $gen = ConvertTo-IsoText (Get-Prop $sch 'generatedUtc' '')
    $value = @{ Sessions = @($sch.sessions); GeneratedUtc = $gen; Stamp = ($gen + '|' + $fi.Length) }
    $script:ScheduleCache = @{ Key = $key; Value = $value }
    return $value
}

# ---------------------------------------------------------------- lock artifacts (no OS-level lock on data files)

function Get-ShareClockOffset {
    <#
      File times on a network share come from the file server's clock, which can differ from this PC's clock.
      Creates a tiny probe file and compares its server timestamp with local UTC; the offset is cached per folder.
      Lock ages are then measured in share time, so clock differences between PCs do not break stale-lock cleanup.
    #>
    param([Parameter(Mandatory)][string]$Dir)
    if ($script:ClockOffsets.ContainsKey($Dir)) { return $script:ClockOffsets[$Dir] }
    $offset = [TimeSpan]::Zero
    try {
        if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
        $probe = Join-Path $Dir ('.clock_' + [guid]::NewGuid().ToString('N') + '.probe')
        $before = [DateTime]::UtcNow
        [IO.File]::WriteAllText($probe, 'x')
        $after = [DateTime]::UtcNow
        $server = (Get-Item -LiteralPath $probe -Force -ErrorAction Stop).LastWriteTimeUtc
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        $mid = $before.AddTicks([long](($after - $before).Ticks / 2))
        $offset = $server - $mid
        if ([Math]::Abs($offset.TotalSeconds) -lt 2) { $offset = [TimeSpan]::Zero }
    } catch { $offset = [TimeSpan]::Zero }
    $script:ClockOffsets[$Dir] = $offset
    return $offset
}

function Get-ShareNowUtc { param([Parameter(Mandatory)][string]$Dir) return [DateTime]::UtcNow + (Get-ShareClockOffset -Dir $Dir) }

function Get-LockAgeSeconds {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Dir)
    try { return ((Get-ShareNowUtc -Dir $Dir) - (Get-Item -LiteralPath $Path -Force -ErrorAction Stop).LastWriteTimeUtc).TotalSeconds } catch { return -1 }
}

function Enter-FileLock {
    <#
      Creates the lock artifact with FileMode.CreateNew, which the file server guarantees only one caller can win
      (a "does it exist?" pre-check alone would let two PCs both think the coast is clear). A lock older than
      -StaleSeconds was left by a crashed PC and is removed. Returns a handle, or $null after -TimeoutSeconds.
    #>
    param([Parameter(Mandatory)][string]$LockPath, [int]$TimeoutSeconds = 0, [int]$StaleSeconds = 30, [string]$Owner = '',
          [int]$RetryMinMs = 150, [int]$RetryMaxMs = 400)
    $dir = Split-Path -Parent $LockPath
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    $rand = New-Object Random
    do {
        if (Test-Path -LiteralPath $LockPath) {
            $age = Get-LockAgeSeconds -Path $LockPath -Dir $dir
            if ($age -gt $StaleSeconds) { Remove-Item -LiteralPath $LockPath -Force -ErrorAction SilentlyContinue }
        }
        try {
            $fs = [IO.File]::Open($LockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read -bor [IO.FileShare]::Delete)
            try {
                $bytes = $script:Utf8NoBom.GetBytes(('{0} | {1} | {2:o}' -f $Owner, [Environment]::MachineName, [DateTime]::UtcNow))
                $fs.Write($bytes, 0, $bytes.Length); $fs.Flush()
            } finally { $fs.Dispose() }
            return [pscustomobject]@{ LockPath = $LockPath; AcquiredUtc = [DateTime]::UtcNow; Dir = $dir }
        } catch [IO.IOException] { } catch [UnauthorizedAccessException] { }
        if ([DateTime]::UtcNow -ge $deadline) { break }
        Start-Sleep -Milliseconds $rand.Next($RetryMinMs, $RetryMaxMs + 1)
    } while ($true)
    return $null
}

function Update-FileLock {
    # Keeps a long-running holder from looking stale (sets the time in share time).
    param([Parameter(Mandatory)]$Handle)
    try { (Get-Item -LiteralPath $Handle.LockPath -Force -ErrorAction Stop).LastWriteTimeUtc = Get-ShareNowUtc -Dir $Handle.Dir } catch { }
}

function Exit-FileLock {
    param($Handle)
    if ($null -eq $Handle) { return }
    Remove-Item -LiteralPath $Handle.LockPath -Force -ErrorAction SilentlyContinue
}

function Write-SchedulerLog {
    param([Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$Message, [string]$Component = 'scheduler')
    try {
        if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
        $line = '{0:o} [{1}] {2}' -f [DateTime]::UtcNow, $Component, $Message
        # One log file per machine per day: no two PCs ever write the same log file.
        $file = Join-Path $Dir ('{0}_{1:yyyyMMdd}.log' -f [Environment]::MachineName, (Get-Date))
        [IO.File]::AppendAllText($file, $line + [Environment]::NewLine, $script:Utf8NoBom)
    } catch { }
}

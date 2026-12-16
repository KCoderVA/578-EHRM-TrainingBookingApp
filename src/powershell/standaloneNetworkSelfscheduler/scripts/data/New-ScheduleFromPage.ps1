# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: builds data\schedule.json (the session list, seat limits and eligible roles the writers use)
  from the schedule embedded in the page (index.html), optionally applying a capacity/Teams-link overrides CSV.
.DESCRIPTION
  The page and the writers must agree on session keys, so the key is built exactly as schedulerBridge.js does:
    "<yyyy-MM-dd> <HH:mm> | <location> | <scenario>"   e.g. "2027-02-22 08:00 | Building 20 - Room 221 | Allergist"
  Every day of a multi-day class shares the unitKey of its Day 1 session (one seat decision for the whole class).
  Overrides CSV columns (blank cell = keep the page value): SessionKey, SeatsMax, SeatsHeld, Active, TeamsLink.
  With -ShareRoot the file is written to <share>\data\schedule.json and, with -Republish, seat counts are
  recounted and republished with the variant's own write lock. The page is read from the repo's copy of the
  share's variant unless -PagePath is given, and no code from the share is run (anyone can edit the share).
.EXAMPLE
  .\New-ScheduleFromPage.ps1 -ShareRoot 'S:\...\EHRMScheduler' -Republish
  .\New-ScheduleFromPage.ps1 -PagePath ..\..\reference\web\v1.8.43_index.reference.html -OutFile .\local\schedule.json
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible.
#>
[CmdletBinding(SupportsShouldProcess)]
param([string]$PagePath, [string]$ShareRoot, [string]$OutFile, [string]$OverridesCsv, [switch]$Republish)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../common/DevCommon.ps1')
$repo = Get-DevRepoRoot
$variant = 'optionB_softLock'
if ($ShareRoot) { $ShareRoot = Resolve-DevShareRoot -ShareRoot $ShareRoot -MustExist; $variant = Resolve-DevVariant -ShareRoot $ShareRoot }
$srcShare = Get-VariantSourceRoot -Variant $variant
. (Join-Path $srcShare 'lib/SchedulerCommon.ps1')

if (-not $PagePath) { $PagePath = Join-Path $srcShare 'web/index.html' }
if (-not $OutFile) {
    if ($ShareRoot) { $OutFile = Join-Path $ShareRoot 'data/schedule.json' } else { $OutFile = Join-Path $repo 'local/schedule.json' }
}

function Get-PageData {
    param([Parameter(Mandatory)][string]$Path)
    $text = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
    $marker = 'const DATA = '
    $i = $text.IndexOf($marker)
    if ($i -lt 0) { throw "No 'const DATA = ' line in $Path (not a generated Schedule Explorer page?)" }
    $start = $i + $marker.Length
    $end = $text.IndexOf("`n", $start)
    if ($end -lt 0) { $end = $text.Length }
    $json = $text.Substring($start, $end - $start).TrimEnd("`r", ' ', ';')
    return (ConvertFrom-Json -InputObject $json)
}

$data = Get-PageData -Path $PagePath
$roles = @($data.roles)
$raw = @($data.sessions)
$keyOf = @{}
foreach ($s in $raw) { $keyOf[[int]$s.id] = '{0} {1} | {2} | {3}' -f $s.d, $s.st, $s.loc, $s.sc }
$firstOfRun = @{}
foreach ($g in ($raw | Where-Object { $null -ne (Get-Prop $_ 'runId') } | Group-Object { [int]$_.runId })) {
    $first = $g.Group | Sort-Object { [int](Get-Prop $_ 'day' 0) } | Select-Object -First 1
    $firstOfRun[[int]$g.Name] = $keyOf[[int]$first.id]
}

$over = @{}
if ($OverridesCsv) { foreach ($o in (Import-Csv -LiteralPath $OverridesCsv)) { if ($o.SessionKey) { $over[$o.SessionKey.Trim()] = $o } } }

$seen = @{}
$sessions = foreach ($s in $raw) {
    $k = $keyOf[[int]$s.id]
    if ($seen.ContainsKey($k)) { throw "Duplicate session key '$k' (two sessions share date, time, room and scenario)." }
    $seen[$k] = $true
    $unit = $k
    $runId = Get-Prop $s 'runId'
    if ($null -ne $runId) { $unit = $firstOfRun[[int]$runId] }
    $row = [ordered]@{
        sessionKey = $k; unitKey = $unit; className = [string](Get-Prop $s 'grp' ''); scenario = [string]$s.sc
        day = [int](Get-Prop $s 'day' 1); days = [int](Get-Prop $s 'days' 1)
        date = [string]$s.d; start = [string]$s.st; end = [string]$s.et; startText = [string]$s.stx; endText = [string]$s.etx; dayOfWeek = [string]$s.dow
        location = [string]$s.loc; isVirtual = [bool][int](Get-Prop $s 'virt' 0); teamsLink = [string](Get-Prop $s 'tl' '')
        seatsMax = [int]$s.cap; seatsHeld = 0; active = $true
        eligibleRoles = @(@($s.roles) | ForEach-Object { $roles[[int]$_] })
    }
    if (-not $row.className) { $row.className = $row.scenario }
    if ($row.day -lt 1) { $row.day = 1 }
    if ($over.ContainsKey($k)) {
        $o = $over[$k]
        if ($o.PSObject.Properties['SeatsMax'] -and "$($o.SeatsMax)".Trim()) { $row.seatsMax = [int]$o.SeatsMax }
        if ($o.PSObject.Properties['SeatsHeld'] -and "$($o.SeatsHeld)".Trim()) { $row.seatsHeld = [int]$o.SeatsHeld }
        if ($o.PSObject.Properties['Active'] -and "$($o.Active)".Trim()) { $row.active = "$($o.Active)".Trim() -match '^(1|true|yes|y)$' }
        if ($o.PSObject.Properties['TeamsLink'] -and "$($o.TeamsLink)".Trim()) { $row.teamsLink = "$($o.TeamsLink)".Trim() }
        $over.Remove($k)
    }
    [pscustomobject]$row
}
foreach ($k in $over.Keys) { Write-Warning "Override for unknown session key ignored: $k" }

$meta = Get-Prop $data 'meta'
$schedule = [pscustomobject][ordered]@{
    schemaVersion = 2; generatedUtc = [DateTime]::UtcNow.ToString('o')
    source = [pscustomobject]@{ page = [IO.Path]::GetFileName($PagePath); scheduleUpdated = [string](Get-Prop $meta 'updated' ''); pageBuilt = [string](Get-Prop $meta 'built' ''); overrides = [string]$OverridesCsv }
    sessions = @($sessions)
}
if ($PSCmdlet.ShouldProcess($OutFile, "write schedule ($(@($sessions).Count) sessions)")) {
    Write-JsonAtomic -Path $OutFile -Object $schedule -Depth 6
    Write-Host ("Wrote {0} sessions ({1} multi-day units) to {2}" -f @($sessions).Count, $firstOfRun.Count, $OutFile)
    if ($Republish) {
        if (-not $ShareRoot) { throw '-Republish needs -ShareRoot.' }
        . (Join-Path $srcShare 'lib/VariantWriter.ps1')
        $snap = Invoke-VariantRepublish -Config (Get-SchedulerConfig -ShareRoot $ShareRoot)
        Write-Host ("Republished {0} sessions from {1} ledger rows." -f @($snap.sessions).Count, $snap.ledgerRows)
    }
}

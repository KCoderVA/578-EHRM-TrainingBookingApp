# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: exports the share's registrations and seat counts to CSV for SharePoint, Power BI or Excel.
.DESCRIPTION
  Read-only on the share. Everything is recounted from the ledger (the published snapshot is not trusted).
  Writes three files to -OutDir (default: the git-ignored local\exports\<time>\ folder; they contain names and
  e-mail addresses, never commit them):
    registrations.csv  who holds or waits for each seat right now, one row per person per class day. Columns
                       match the Registrations sheet of the master schedule workbook (v1.8.42 redesign).
    sessions.csv       seat numbers per session plus the confirmed e-mail list, matching the workbook's
                       Sessions columns (SeatsMax/Held/Taken/Available/Waitlisted, RegisteredStudentEmails).
    ledger.csv         the raw audit trail: every Register and Cancel row in the order it was written.
  Session keys ("<date> <time> | <location> | <scenario>") are the same keys the workbook and SharePoint list use.
.EXAMPLE
  .\Export-RegistrationsToCsv.ps1 -ShareRoot '\\server\share\Informatics\EHRMScheduler_B'
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible.
#>
[CmdletBinding()]
param([string]$ShareRoot, [string]$OutDir)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../common/DevCommon.ps1')
$ShareRoot = Resolve-DevShareRoot -ShareRoot $ShareRoot -MustExist
$variant = Resolve-DevVariant -ShareRoot $ShareRoot
. (Join-Path (Get-VariantSourceRoot -Variant $variant) 'lib/SchedulerCommon.ps1')
$cfg = Get-SchedulerConfig -ShareRoot $ShareRoot
if (-not $OutDir) { $OutDir = Join-Path (Get-DevRepoRoot) ('local/exports/' + (Get-Date).ToString('yyyyMMdd-HHmmss')) }
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$sch = Get-Schedule -Config $cfg
$ledger = @()
if (Test-Path -LiteralPath $cfg.Paths.Ledger) { $ledger = Read-Ledger -Path $cfg.Paths.Ledger }
$tracker = Get-RegistrationState -Sessions $sch.Sessions -Ledger $ledger
$idx = $tracker.Index

# First time each submission was written (for SubmittedAt), keyed by submissionId.
$submitted = @{}
foreach ($row in $ledger) { $id = [string]$row.submissionId; if (-not $submitted.ContainsKey($id)) { $submitted[$id] = ConvertTo-IsoText (Get-Prop $row 'submittedUtc' '') } }

$regRows = New-Object System.Collections.ArrayList
$confirmedBySession = @{}
foreach ($unit in @($tracker.ByUnit.Keys | Sort-Object)) {
    $line = Get-UnitStanding -Tracker $tracker -Unit $unit
    $members = @($unit); if ($idx.Members.ContainsKey($unit)) { $members = @($idx.Members[$unit].ToArray()) }
    $seat = 0
    foreach ($e in $line) {
        if ($e.status -eq 'Confirmed') { $seat++ }
        foreach ($key in $members) {
            $s = $idx.ByKey[$key]
            $start = ''; $scenario = ''
            if ($null -ne $s) { $start = '{0} {1}' -f $s.date, $s.start; $scenario = [string](Get-Prop $s 'scenario' '') }
            $reason = ''; $seatNo = ''
            if ($e.status -eq 'Waitlisted') { $reason = 'Waitlist position ' + $e.position } else { $seatNo = $seat }
            [void]$regRows.Add([pscustomobject][ordered]@{
                    RegistrationId_number     = $e.seq
                    SessionKey_text           = $key
                    studentEmail_text         = $e.email
                    studentName_text          = $e.name
                    reservationRole_text      = $e.role
                    reservationScenario_text  = $scenario
                    reservationStart_datetime = $start
                    RegistrationStatus_text   = $(if ($e.status -eq 'Confirmed') { 'Active' } else { 'Waitlisted' })
                    SubmittedAt_datetime      = $submitted[[string]$e.submissionId]
                    StatusChangedAt_datetime  = ''
                    StatusReason_text         = $reason
                    ActiveSeatNumber_number   = $seatNo
                    CapacityCheck_text        = $e.status
                    SubmissionId_text         = $e.submissionId
                })
            if ($e.status -eq 'Confirmed') {
                if (-not $confirmedBySession.ContainsKey($key)) { $confirmedBySession[$key] = New-Object System.Collections.ArrayList }
                [void]$confirmedBySession[$key].Add($e.email)
            }
        }
    }
}
$regRows | Export-DevCsv -Path (Join-Path $OutDir 'registrations.csv')

$summary = Get-SeatSummary -Sessions $sch.Sessions -Tracker $tracker
$sumBy = @{}; foreach ($x in $summary) { $sumBy[$x.sessionKey] = $x }
$sessRows = foreach ($s in $sch.Sessions) {
    $k = [string]$s.sessionKey; $x = $sumBy[$k]
    $emails = ''; if ($confirmedBySession.ContainsKey($k)) { $emails = ($confirmedBySession[$k] -join '; ') }
    [pscustomobject][ordered]@{
        SessionKey_text                   = $k
        MultiDayFirstSessionKey_text      = $(if ([int](Get-Prop $s 'days' 1) -gt 1) { [string]$x.unitKey } else { '' })
        ClassName_text                    = [string](Get-Prop $s 'className' '')
        ScenarioName_text                 = [string](Get-Prop $s 'scenario' '')
        DayNumber_number                  = [int](Get-Prop $s 'day' 1)
        DaysInClass_number                = [int](Get-Prop $s 'days' 1)
        TrainingDate_date                 = [string]$s.date
        TrainingStartTime_text            = [string](Get-Prop $s 'startText' $s.start)
        TrainingEndTime_text              = [string](Get-Prop $s 'endText' '')
        LocationCombined_text             = [string](Get-Prop $s 'location' '')
        IsVirtual_text                    = $(if ([bool](Get-Prop $s 'isVirtual' $false)) { 'Yes' } else { 'No' })
        TeamsLink_text                    = [string](Get-Prop $s 'teamsLink' '')
        sessionActive_text                = $(if ([bool](Get-Prop $s 'active' $true)) { 'Yes' } else { 'No' })
        SeatsMax_number                   = $x.seatsMax
        SeatsHeld_number                  = $x.seatsHeld
        SeatsTaken_number                 = $x.seatsTaken
        SeatsAvailable_number             = $x.seatsAvailable
        SeatsWaitlisted_number            = $x.seatsWaitlisted
        SessionStatus_text                = $x.status
        RegisteredStudentEmails_multitext = $emails
    }
}
@($sessRows) | Export-DevCsv -Path (Join-Path $OutDir 'sessions.csv')

$seq = 0
$ledger | ForEach-Object {
    $seq++
    [pscustomobject][ordered]@{ Seq = $seq; action = (Get-Prop $_ 'action' 'Register'); submissionId = $_.submissionId; submittedUtc = (ConvertTo-IsoText (Get-Prop $_ 'submittedUtc' ''))
        recordedUtc = (ConvertTo-IsoText (Get-Prop $_ 'recordedUtc' '')); sessionKey = $_.sessionKey; email = $_.email; name = (Get-Prop $_ 'name' ''); role = (Get-Prop $_ 'role' '')
        submittedBy = (Get-Prop $_ 'submittedBy' ''); machine = (Get-Prop $_ 'machine' '') }
} | Export-DevCsv -Path (Join-Path $OutDir 'ledger.csv')

Write-Host ("Exported {0} registration rows, {1} sessions and {2} ledger rows to {3} (contains names and e-mails: never commit)." -f $regRows.Count, @($sessRows).Count, @($ledger).Count, $OutDir)

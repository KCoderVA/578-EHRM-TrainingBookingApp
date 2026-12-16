# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: exports the share's ledger and seat snapshot to CSV files for SharePoint import, Power BI or the repo.
.DESCRIPTION
  Read-only on the share. The output goes to the git-ignored local\ folder because the ledger holds names and e-mails
  (PII). Never commit the output.
.EXAMPLE
  .\Export-RegistrationsToCsv.ps1 -ShareRoot 'S:\Informatics\EHRMScheduler'
.NOTES
  Version 0.1.0 (scaffold). Columns match the Registrations sheet of the master schedule workbook.
#>
[CmdletBinding()]
param([string]$ShareRoot, [string]$OutDir)

$ErrorActionPreference = 'Stop'
$repo = Resolve-Path (Join-Path $PSScriptRoot '../..')
if (-not $ShareRoot) { $ShareRoot = (Get-Content (Join-Path $repo 'config/devSettings.local.json') -Raw | ConvertFrom-Json).shareRoot }
if (-not $OutDir) { $OutDir = Join-Path $repo 'local/exports' }
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')

$ledgerPath = Join-Path $ShareRoot 'data/registrations.ndjson'
if (Test-Path -LiteralPath $ledgerPath) {
    Get-Content -LiteralPath $ledgerPath -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json } |
        Select-Object @{ n = 'SessionKey_text'; e = { $_.sessionKey } }, @{ n = 'studentEmail_text'; e = { $_.email } }, @{ n = 'studentName_text'; e = { $_.name } },
            @{ n = 'reservationRole_text'; e = { $_.role } }, @{ n = 'RegistrationStatus_text'; e = { $_.status } },
            @{ n = 'SubmittedAt_datetime'; e = { $_.submittedUtc } }, @{ n = 'StatusReason_text'; e = { $_.reason } }, @{ n = 'SubmissionId_text'; e = { $_.submissionId } } |
        Export-Csv -LiteralPath (Join-Path $OutDir "registrations_$stamp.csv") -NoTypeInformation -Encoding UTF8
}
$snap = Get-Content -LiteralPath (Join-Path $ShareRoot 'data/snapshots/sessions.json') -Raw | ConvertFrom-Json
$snap.sessions | Select-Object sessionKey, className, date, start, end, location, isVirtual, seatsMax, seatsTaken, seatsAvailable, seatsWaitlisted, status |
    Export-Csv -LiteralPath (Join-Path $OutDir "sessions_$stamp.csv") -NoTypeInformation -Encoding UTF8
Write-Host "Exported to $OutDir (git-ignored; contains PII)."

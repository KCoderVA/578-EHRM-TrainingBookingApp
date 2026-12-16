# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script (option A/C only; option B needs no ingest): runs the ingest job every few seconds until you stop it (Ctrl+C). Run it on ONE machine only.
.EXAMPLE
  .\Start-IngestLoop.ps1 -IntervalSeconds 60
.NOTES
  Version 0.1.0. The ingest job also guards itself with a lock file, so an accidental second copy exits quietly.
  For unattended use, register the single-run script with Task Scheduler instead (see docs/plans).
#>
[CmdletBinding()]
param([string]$ShareRoot, [int]$IntervalSeconds = 60)

$repo = Resolve-Path (Join-Path $PSScriptRoot '../..')
if (-not $ShareRoot) { $ShareRoot = (Get-Content (Join-Path $repo 'config/devSettings.local.json') -Raw | ConvertFrom-Json).shareRoot }
$ingest = Join-Path $ShareRoot 'ingest/Invoke-SchedulerIngest.ps1'
Write-Host "Ingest loop on $ShareRoot every $IntervalSeconds s. Ctrl+C to stop."
while ($true) {
    try { & $ingest -ShareRoot $ShareRoot } catch { Write-Warning $_.Exception.Message }
    Start-Sleep -Seconds $IntervalSeconds
}

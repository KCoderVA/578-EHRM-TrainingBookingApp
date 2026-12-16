# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script (option A/C only): ingests the share's inbox every -IntervalSeconds until Ctrl+C.
.DESCRIPTION
  In the default "hybrid" mode users' watchers ingest by themselves, so this loop is only a backstop (and is
  required in "scheduledOnly" mode, i.e. pure option A). Uses the repo's copy of the ingest code, never the
  share's. The ingest lock means a second copy, or a watcher ingesting at the same moment, simply skips a turn.
  For unattended use, schedule -Once with Task Scheduler instead of leaving a window open.
.EXAMPLE
  .\Start-IngestLoop.ps1 -ShareRoot '\\server\share\Informatics\EHRMScheduler_AC' -IntervalSeconds 60
.EXAMPLE
  .\Start-IngestLoop.ps1 -Once
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible.
#>
[CmdletBinding()]
param([string]$ShareRoot, [int]$IntervalSeconds = 0, [switch]$Once)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../common/DevCommon.ps1')
$ShareRoot = Resolve-DevShareRoot -ShareRoot $ShareRoot -MustExist
$variant = Resolve-DevVariant -ShareRoot $ShareRoot
if ($variant -ne 'optionAC_inboxIngest') { throw "This share runs '$variant'. Only option A/C has an inbox to ingest." }
$lib = Join-Path (Get-VariantSourceRoot -Variant $variant) 'lib'
. (Join-Path $lib 'SchedulerCommon.ps1')
. (Join-Path $lib 'VariantWriter.ps1')
$cfg = Get-SchedulerConfig -ShareRoot $ShareRoot
if ($IntervalSeconds -le 0) { $IntervalSeconds = [int](Get-DevSetting 'ingestIntervalSeconds' $cfg.Settings.ingest.intervalSeconds) }
$cache = New-LedgerCache

if (-not $Once) { Write-Host "Ingesting $ShareRoot every $IntervalSeconds s. Ctrl+C to stop." }
do {
    try {
        $r = Invoke-InboxIngest -Config $cfg -Cache $cache -LockTimeoutSeconds 5 -Trigger 'loop'
        if (-not $r.Ran) { Write-Host ('{0:HH:mm:ss} skipped (someone else is ingesting)' -f (Get-Date)) }
        elseif ($r.Files -gt 0) { Write-Host ('{0:HH:mm:ss} {1} file(s), {2} ledger row(s)' -f (Get-Date), $r.Files, $r.Rows) }
    } catch { Write-Warning $_.Exception.Message }
    if ($Once) { break }
    Start-Sleep -Seconds $IntervalSeconds
} while ($true)

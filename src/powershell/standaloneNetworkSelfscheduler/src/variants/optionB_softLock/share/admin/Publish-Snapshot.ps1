# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Admin: recounts every seat from the ledger and republishes data\snapshots\sessions.json, using the variant's
  own write lock. Run after the schedule (data\schedule.json) or capacities change. Identical in every variant.
.EXAMPLE
  .\Publish-Snapshot.ps1 -ShareRoot 'S:\...\EHRMScheduler'
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible.
#>
[CmdletBinding(SupportsShouldProcess)]
param([string]$ShareRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/SchedulerCommon.ps1')
. (Join-Path $PSScriptRoot '../lib/VariantWriter.ps1')
$cfg = Get-SchedulerConfig -ShareRoot $ShareRoot
if ($PSCmdlet.ShouldProcess($cfg.Paths.Snapshot, "recount and republish ($($cfg.Variant))")) {
    $snap = Invoke-VariantRepublish -Config $cfg
    Write-SchedulerLog -Dir $cfg.Paths.Logs -Component 'admin' -Message "snapshot republished ($(@($snap.sessions).Count) sessions)"
    Write-Host ("Republished {0} sessions from {1} ledger rows." -f @($snap.sessions).Count, $snap.ledgerRows)
}

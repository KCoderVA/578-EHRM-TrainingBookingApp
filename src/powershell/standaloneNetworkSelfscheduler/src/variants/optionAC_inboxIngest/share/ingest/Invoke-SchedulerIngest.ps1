# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  OPTION A entry point: processes every request waiting in data\inbox once (decide seats, append the ledger,
  publish the snapshot and status files). Run on a schedule or on demand. Option C watchers use the same code and
  the same data\locks\ingest.lock, so a scheduled run and a watcher can never ingest at the same time.
.EXAMPLE
  .\Invoke-SchedulerIngest.ps1 -ShareRoot 'S:\...\EHRMScheduler'
  .\Invoke-SchedulerIngest.ps1 -WhatIf        # only reports how many requests are waiting
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible.
#>
[CmdletBinding(SupportsShouldProcess)]
param([string]$ShareRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path, [int]$LockTimeoutSeconds = 0, [switch]$ForcePublish)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/SchedulerCommon.ps1')
. (Join-Path $PSScriptRoot '../lib/VariantWriter.ps1')
$cfg = Get-SchedulerConfig -ShareRoot $ShareRoot
$waiting = @(Get-ChildItem -LiteralPath $cfg.Paths.Inbox -Filter '*.json' -File -ErrorAction SilentlyContinue).Count
if (-not $PSCmdlet.ShouldProcess($cfg.Paths.Inbox, "ingest $waiting waiting request(s)")) { return }
$r = Invoke-InboxIngest -Config $cfg -LockTimeoutSeconds $LockTimeoutSeconds -ForcePublish:$ForcePublish -Trigger 'scheduled'
if (-not $r.Ran) { Write-Host 'Another ingest is running; nothing done.' } else { Write-Host ("Processed {0} file(s), {1} ledger row(s)." -f $r.Files, $r.Rows) }

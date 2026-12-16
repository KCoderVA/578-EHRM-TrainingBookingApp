# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: creates the empty folder layout on the target share (once) and prints the permissions to request.
.EXAMPLE
  .\Initialize-ShareLayout.ps1 -ShareRoot 'S:\Informatics\EHRMScheduler' -WhatIf
.NOTES
  Version 0.1.0. Does not change permissions (that needs the share owner / IT). Safe to re-run.
#>
[CmdletBinding(SupportsShouldProcess)]
param([string]$ShareRoot)

$ErrorActionPreference = 'Stop'
$repo = Resolve-Path (Join-Path $PSScriptRoot '../..')
if (-not $ShareRoot) {
    $local = Join-Path $repo 'config/devSettings.local.json'
    if (-not (Test-Path $local)) { throw 'Pass -ShareRoot, or copy config/devSettings.template.json to config/devSettings.local.json and fill it in.' }
    $ShareRoot = (Get-Content $local -Raw | ConvertFrom-Json).shareRoot
}
if ([string]::IsNullOrWhiteSpace($ShareRoot) -or $ShareRoot -like '*REPLACE*') { throw 'ShareRoot is not set.' }

$folders = 'launcher', 'watcher', 'ingest', 'lib', 'web', 'config', 'data', 'data/snapshots', 'data/inbox', 'data/status', 'data/users', 'data/processed', 'data/archive', 'logs'
foreach ($f in $folders) {
    $full = Join-Path $ShareRoot $f
    if (-not (Test-Path -LiteralPath $full)) {
        if ($PSCmdlet.ShouldProcess($full, 'create folder')) { New-Item -ItemType Directory -Path $full -Force | Out-Null }
    }
}

@"

Permissions to request from the share owner / IT (see docs/research/v0.1.0_feasibilityAndSecurity.md):
  All employees (read):            <root> and everything below it EXCEPT the two items below
  All employees (create files):    data\inbox   -> "Create files / write data", NOT "delete" or "modify" other users' files
  All employees (no access):       data\registrations.ndjson, data\processed, data\archive, data\ingest.lock (ingest only; keeps names and e-mails private)
  Scheduler operators (modify):    everything (the developer account that runs ingest and publish)
NOTE: all employees already have read+write on the share, so these restrictions are hardening choices (anyone could otherwise edit or delete the ledger). Confirm the model in ADR-001.
"@ | Write-Host

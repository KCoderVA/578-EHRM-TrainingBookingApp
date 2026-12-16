# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: copies one variant's code (src/variants/<Variant>/share) to the share (launcher, watcher, ingest if the variant has one, lib, web, config).
.DESCRIPTION
  Never touches the live data (data\, logs\). Existing files are archived under <share>\data\archive\publish_<time>
  before they are overwritten, so a bad publish can be rolled back by copying that folder back.
.EXAMPLE
  .\Publish-ToShare.ps1 -ShareRoot 'S:\Informatics\EHRMScheduler' -WhatIf
.NOTES
  Version 0.1.0 (scaffold, untested against a real share).
#>
[CmdletBinding(SupportsShouldProcess)]
param([string]$ShareRoot, [ValidateSet('optionB_softLock', 'optionAC_inboxIngest')][string]$Variant = 'optionB_softLock')

$ErrorActionPreference = 'Stop'
$repo = Resolve-Path (Join-Path $PSScriptRoot '../..')
if (-not $ShareRoot) {
    $local = Join-Path $repo 'config/devSettings.local.json'
    if (-not (Test-Path $local)) { throw 'Pass -ShareRoot, or create config/devSettings.local.json (see the template).' }
    $ShareRoot = (Get-Content $local -Raw | ConvertFrom-Json).shareRoot
}
if ([string]::IsNullOrWhiteSpace($ShareRoot) -or $ShareRoot -like '*REPLACE*') { throw 'ShareRoot is not set.' }
if (-not (Test-Path -LiteralPath $ShareRoot)) { throw "Share root not found: $ShareRoot (run Initialize-ShareLayout.ps1 first)" }

$codeFolders = 'launcher', 'watcher', 'ingest', 'lib', 'web', 'config'  # missing folders in a variant are skipped
$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
$backup = Join-Path $ShareRoot "data/archive/publish_$stamp"

foreach ($f in $codeFolders) {
    $src = Join-Path $repo "src/variants/$Variant/share/$f"
    $dst = Join-Path $ShareRoot $f
    if (-not (Test-Path $src)) { continue }
    if ((Test-Path $dst) -and $PSCmdlet.ShouldProcess($dst, "archive current copy to $backup")) {
        Copy-Item -LiteralPath $dst -Destination (Join-Path $backup $f) -Recurse -Force
    }
    if ($PSCmdlet.ShouldProcess($dst, "publish $f")) {
        New-Item -ItemType Directory -Path $dst -Force | Out-Null
        Copy-Item -Path (Join-Path $src '*') -Destination $dst -Recurse -Force
    }
}
$ver = (Get-Content (Join-Path $repo 'VERSION') -Raw).Trim()
if ($PSCmdlet.ShouldProcess($ShareRoot, "write VERSION $ver")) { Set-Content -LiteralPath (Join-Path $ShareRoot 'VERSION') -Value $ver -Encoding ASCII }
Write-Host "Published $Variant v$ver to $ShareRoot. Previous copy: $backup"

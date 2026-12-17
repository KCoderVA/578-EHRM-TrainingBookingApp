# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: publishes one variant's code (src\variants\<Variant>\share) to the share and records what was
  published in <share>\publish.json.
.DESCRIPTION
  Steps:
    1. Copies the code folders (launcher, watcher, admin, ingest, lib, web, config) to a local staging folder,
       plus tools\ (the workstation readiness checker) with -IncludeReadinessTool.
    2. Optionally signs every .ps1 in the staging copy (-CertificateThumbprint), so signing never changes the repo.
    3. Archives the share's current code folders to data\archive\publish_<time> (roll back by copying them back).
    4. Copies the staging folders over the share's, then removes files the new version no longer has.
    5. Writes VERSION and publish.json (version, variant, who, when, SHA-256 of every code file). The health
       check compares the share against publish.json, because every employee can edit files on the share.
  Never touches data\ or logs\. Refuses to publish a different variant over a share that already has one.
  Publish outside clinic hours: a user who launches during the copy could load a mix of old and new files.
.EXAMPLE
  .\Publish-ToShare.ps1 -ShareRoot '\\server\share\Informatics\EHRMScheduler_B' -Variant optionB_softLock
.EXAMPLE
  .\Publish-ToShare.ps1 -CertificateThumbprint 0123ABCD... -IncludeReadinessTool -WhatIf
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible (signing needs Windows).
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ShareRoot,
    [ValidateSet('optionB_softLock', 'optionAC_inboxIngest')][string]$Variant,
    [switch]$SkipConfig,
    [switch]$IncludeReadinessTool,
    [string]$CertificateThumbprint,
    [string]$TimestampServer
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../common/DevCommon.ps1')
$ShareRoot = Resolve-DevShareRoot -ShareRoot $ShareRoot -MustExist
$Variant = Resolve-DevVariant -Variant $Variant -ShareRoot $ShareRoot
$src = Get-VariantSourceRoot -Variant $Variant
. (Join-Path $src 'lib/SchedulerCommon.ps1')

$existing = Get-ShareVariant -ShareRoot $ShareRoot
if ($existing -and $existing -ne $Variant) {
    throw "This share runs '$existing'. Publishing '$Variant' over it would mix two write models on one ledger. Use the share folder for '$Variant'."
}

$folders = @('launcher', 'watcher', 'admin', 'ingest', 'lib', 'web')
if (-not $SkipConfig) { $folders += 'config' }
$stage = Join-Path ([IO.Path]::GetTempPath()) ('schedPublish_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage -Force | Out-Null
try {
    foreach ($f in $folders) {
        $from = Join-Path $src $f
        if (Test-Path -LiteralPath $from) { Copy-Item -LiteralPath $from -Destination (Join-Path $stage $f) -Recurse -Force }
    }
    if ($IncludeReadinessTool) {
        $tools = Join-Path $stage 'tools'
        New-Item -ItemType Directory -Path $tools -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path (Get-DevRepoRoot) 'scripts/testing/Test-WorkstationReadiness.ps1') -Destination $tools
        $bat = @(
            '@echo off'
            'REM Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA). Licensed under the Apache License, Version 2.0.'
            'REM Pilot users double-click this to check their PC can run the EHRM class scheduler. Read-only except one report file.'
            'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Test-WorkstationReadiness.ps1" -ShareRoot "%~dp0.." -Report'
            'pause'
        )
        [IO.File]::WriteAllText((Join-Path $tools 'Check-My-Computer.bat'), (($bat -join "`r`n") + "`r`n"), [Text.Encoding]::ASCII)
        $folders += 'tools'
    }
    # Everything published must be readable as text by Windows PowerShell 5.1 (BOM rules are checked by the tests).
    Get-ChildItem -LiteralPath $stage -Recurse -File -Filter '.gitkeep' | Remove-Item -Force

    if ($CertificateThumbprint) {
        $signArgs = @{ Path = $stage; CertificateThumbprint = $CertificateThumbprint }
        if ($TimestampServer) { $signArgs.TimestampServer = $TimestampServer }
        & (Join-Path $PSScriptRoot 'Set-CodeSignature.ps1') @signArgs
    }

    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $backup = Join-Path $ShareRoot "data/archive/publish_$stamp"
    foreach ($f in $folders) {
        $dst = Join-Path $ShareRoot $f
        if ((Test-Path -LiteralPath $dst) -and @(Get-ChildItem -LiteralPath $dst -Recurse -File -Force).Count -gt 0) {
            if ($PSCmdlet.ShouldProcess($dst, "archive current copy to $backup")) {
                New-Item -ItemType Directory -Path $backup -Force | Out-Null
                Copy-Item -LiteralPath $dst -Destination (Join-Path $backup $f) -Recurse -Force
            }
        }
    }
    foreach ($f in $folders) {
        $from = Join-Path $stage $f
        if (-not (Test-Path -LiteralPath $from)) { continue }
        $dst = Join-Path $ShareRoot $f
        if ($PSCmdlet.ShouldProcess($dst, "publish $f")) {
            New-Item -ItemType Directory -Path $dst -Force | Out-Null
            Copy-Item -Path (Join-Path $from '*') -Destination $dst -Recurse -Force
            # Files the new version no longer has (they were archived above).
            $want = @{}
            foreach ($x in @(Get-ChildItem -LiteralPath $from -Recurse -File -Force)) { $want[$x.FullName.Substring($from.Length).TrimStart('\', '/')] = $true }
            foreach ($x in @(Get-ChildItem -LiteralPath $dst -Recurse -File -Force)) {
                $rel = $x.FullName.Substring($dst.Length).TrimStart('\', '/')
                if (-not $want.ContainsKey($rel) -and $x.Name -ne '.gitkeep') { Remove-Item -LiteralPath $x.FullName -Force; Write-Host "  removed old file $f/$rel" }
            }
        }
    }

    $ver = Get-DevVersion
    if ($PSCmdlet.ShouldProcess($ShareRoot, "write VERSION $ver and publish.json")) {
        Set-Content -LiteralPath (Join-Path $ShareRoot 'VERSION') -Value $ver -Encoding ASCII
        $files = Get-DevFileManifest -Root $ShareRoot
        $manifest = [pscustomobject][ordered]@{
            schemaVersion = 1; version = $ver; variant = $Variant; publishedUtc = [DateTime]::UtcNow.ToString('o')
            publishedBy = $(if ($env:USERNAME) { $env:USERNAME } else { [string]$env:USER }); machine = [Environment]::MachineName; signed = [bool]$CertificateThumbprint
            configPublished = -not $SkipConfig; files = $files
        }
        Write-JsonAtomic -Path (Join-Path $ShareRoot 'publish.json') -Object $manifest -Depth 5
        Write-SchedulerLog -Dir (Join-Path $ShareRoot 'logs') -Component 'publish' -Message "published $Variant v$ver ($($files.Count) files, signed=$($manifest.signed))"
        $prevNote = ''; if (Test-Path -LiteralPath $backup) { $prevNote = " Previous code: $backup" }
        Write-Host ("Published {0} v{1} to {2} ({3} files).{4}" -f $Variant, $ver, $ShareRoot, $files.Count, $prevNote)
    }
    if (-not (Test-Path -LiteralPath (Join-Path $ShareRoot 'data/schedule.json'))) {
        Write-Host "Next: ..\data\New-ScheduleFromPage.ps1 -ShareRoot '$ShareRoot' -Republish   (no data\schedule.json yet)" -ForegroundColor Yellow
    }
} finally {
    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
}

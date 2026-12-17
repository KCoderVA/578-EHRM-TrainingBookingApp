# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Shared helpers for the developer scripts under scripts\ (dot-source it; never copied to the share).
.DESCRIPTION
  Resolves the share root and variant (parameter > config\devSettings.local.json > the share's own config), knows
  which share folders hold code (published from the repo) versus live data (never touched by a publish), and
  builds the publish manifest (publish.json) that the health check uses to spot edited code on the share.
  Every employee can write to the share, so the manifest is how the developer notices a changed file.
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible.
#>

Set-StrictMode -Version 2.0

$script:DevRepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$script:DevVariants = @('optionB_softLock', 'optionAC_inboxIngest')
# Share folders that hold code. Everything else on the share (data\, logs\) is live data.
$script:DevCodeFolders = @('launcher', 'watcher', 'admin', 'ingest', 'lib', 'web', 'config', 'tools')

function Get-DevRepoRoot { return $script:DevRepoRoot }

function Test-DevIsWindows { return ($env:OS -eq 'Windows_NT') }

function Get-DevSettings {
    # config\devSettings.local.json (git-ignored). Missing file = empty settings.
    $path = Join-Path $script:DevRepoRoot 'config/devSettings.local.json'
    if (-not (Test-Path -LiteralPath $path)) { return [pscustomobject]@{} }
    return (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json)
}

function Get-DevSetting {
    param([Parameter(Mandatory)][string]$Name, $Default = $null)
    $s = Get-DevSettings
    $p = $s.PSObject.Properties[$Name]
    if ($null -eq $p -or $null -eq $p.Value -or "$($p.Value)" -eq '') { return $Default }
    return $p.Value
}

function Resolve-DevShareRoot {
    # -ShareRoot wins; otherwise shareRoot from config\devSettings.local.json. Placeholders are refused.
    param([string]$ShareRoot, [switch]$MustExist)
    if ([string]::IsNullOrWhiteSpace($ShareRoot)) { $ShareRoot = [string](Get-DevSetting 'shareRoot' '') }
    if ([string]::IsNullOrWhiteSpace($ShareRoot) -or $ShareRoot -like '*REPLACE*') {
        throw 'No share root. Pass -ShareRoot, or copy config/devSettings.template.json to config/devSettings.local.json and set shareRoot.'
    }
    $ShareRoot = $ShareRoot.TrimEnd('\', '/')
    if ($MustExist -and -not (Test-Path -LiteralPath $ShareRoot)) { throw "Share root not found: $ShareRoot (run scripts/deploy/Initialize-ShareLayout.ps1 first)." }
    return $ShareRoot
}

function Get-ShareVariant {
    # The variant recorded in the share's config\schedulerConfig.json, or $null when there is none yet.
    param([Parameter(Mandatory)][string]$ShareRoot)
    $cfgPath = Join-Path $ShareRoot 'config/schedulerConfig.json'
    if (-not (Test-Path -LiteralPath $cfgPath)) { return $null }
    try {
        $cfg = Get-Content -LiteralPath $cfgPath -Raw | ConvertFrom-Json
        $p = $cfg.PSObject.Properties['variant']
        if ($null -ne $p) { return [string]$p.Value }
    } catch { }
    return $null
}

function Resolve-DevVariant {
    # -Variant wins; then the share's own config; then devSettings.local.json; then option B.
    param([string]$Variant, [string]$ShareRoot)
    if ($Variant) { $v = $Variant }
    else {
        $v = $null
        if ($ShareRoot -and (Test-Path -LiteralPath $ShareRoot)) { $v = Get-ShareVariant -ShareRoot $ShareRoot }
        if (-not $v) { $v = [string](Get-DevSetting 'variant' 'optionB_softLock') }
    }
    if ($script:DevVariants -notcontains $v) { throw "Unknown variant '$v'. Use one of: $($script:DevVariants -join ', ')." }
    return $v
}

function Get-VariantSourceRoot {
    # The repo folder that mirrors the share for one variant: src\variants\<variant>\share
    param([Parameter(Mandatory)][string]$Variant)
    return (Join-Path $script:DevRepoRoot "src/variants/$Variant/share")
}

function Get-DevFileManifest {
    <#
      SHA-256 of every file under the code folders of -Root (a share or a staging copy), as relative paths with
      forward slashes, sorted. .gitkeep files are skipped.
    #>
    param([Parameter(Mandatory)][string]$Root)
    $rootFull = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\', '/')
    $out = foreach ($f in $script:DevCodeFolders) {
        $dir = Join-Path $rootFull $f
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($file in @(Get-ChildItem -LiteralPath $dir -Recurse -File -Force | Where-Object { $_.Name -ne '.gitkeep' })) {
            $rel = $file.FullName.Substring($rootFull.Length).TrimStart('\', '/').Replace('\', '/')
            [pscustomobject][ordered]@{ path = $rel; sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash; bytes = $file.Length }
        }
    }
    return , @($out | Sort-Object path)
}

function Compare-DevFileManifest {
    # Differences between a manifest (publish.json files) and what is on disk now: Changed, Missing, Extra.
    param([Parameter(Mandatory)][string]$Root, [object[]]$Expected)
    $now = Get-DevFileManifest -Root $Root
    $want = @{}; foreach ($e in @($Expected)) { if ($null -ne $e) { $want[[string]$e.path] = [string]$e.sha256 } }
    $have = @{}; foreach ($n in $now) { $have[$n.path] = $n.sha256 }
    $diff = New-Object System.Collections.ArrayList
    foreach ($k in $want.Keys) {
        if (-not $have.ContainsKey($k)) { [void]$diff.Add([pscustomobject]@{ path = $k; change = 'Missing' }) }
        elseif ($have[$k] -ne $want[$k]) { [void]$diff.Add([pscustomobject]@{ path = $k; change = 'Changed' }) }
    }
    foreach ($k in $have.Keys) { if (-not $want.ContainsKey($k)) { [void]$diff.Add([pscustomobject]@{ path = $k; change = 'Extra' }) } }
    return , @($diff.ToArray() | Sort-Object path)
}

function Export-DevCsv {
    # Export-Csv that Excel and SharePoint read correctly from either PowerShell: UTF-8 with a BOM, no type line.
    param([Parameter(Mandatory)][string]$Path, [Parameter(ValueFromPipeline)]$InputObject)
    begin { $items = New-Object System.Collections.ArrayList }
    process { if ($null -ne $InputObject) { [void]$items.Add($InputObject) } }
    end {
        $opt = @{ LiteralPath = $Path; Encoding = 'UTF8' }
        if ($PSVersionTable.PSVersion.Major -lt 6) { $opt.NoTypeInformation = $true } else { $opt.Encoding = 'utf8BOM' }
        $items | Export-Csv @opt
    }
}

function Get-DevVersion { return (Get-Content -LiteralPath (Join-Path $script:DevRepoRoot 'VERSION') -Raw).Trim() }

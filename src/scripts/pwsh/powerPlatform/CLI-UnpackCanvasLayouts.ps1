<#
    Copyright 2026-12-11 Coder, Kyle J. (github.com/KCoderVA)

    Licensed under the Apache License, Version 2.0 (the "License");
    you may not use this file except in compliance with the License.
    You may obtain a copy of the License at

        http://www.apache.org/licenses/LICENSE-2.0

    Unless required by applicable law or agreed to in writing, software
    distributed under the License is distributed on an "AS IS" BASIS,
    WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
    See the License for the specific language governing permissions and
    limitations under the License.
#>

#Requires -Version 7.0

<#
.SYNOPSIS
    Unpacks a Canvas .msapp into one or more pac layouts, working around
    "PA3999: Unable to parse template file modernDataGrid" for the legacy layout.

.DESCRIPTION
    "pac canvas unpack --layout SourceCode" works on every export. The legacy layout (selected
    by "--layout Experimental", and also used when --layout is omitted) runs the older
    PowerApps-Language-Tooling parser, which loads each control template's <property> list
    into a dictionary. The modernDataGrid 1.8.0 template declares Items, Pagination, PageSize,
    DelegateSearch, CurrentPage, ItemsCount and AllItemsLoaded twice, once with
    enabledForFeatureGate="Controls.ModernDataGridPagination" and once with
    disabledForFeatureGate="Controls.ModernDataGridPagination". Studio only ever uses one
    variant, but the legacy parser adds both, hits a duplicate key and reports PA3999.

    For the Default/Experimental layouts this script first runs a normal unpack. Only if that
    fails with PA3999 does it build a temporary copy of the .msapp in which the
    disabledForFeatureGate variant of each duplicated property is removed from
    References\Templates.json (zip entry names, including their backslashes, are preserved -
    rewriting them as forward slashes makes pac fail with PA3002 instead), then unpacks that
    copy. The original .msapp is never modified.

    The patched legacy output is a READ-ONLY reference for diffing and review. Do not
    "pac canvas pack" it into an app for import: its pkgs\modernDataGrid.xml lacks the
    feature-gate variants Studio expects. Use the exported .msapp (or the SourceCode layout)
    as the deployable artifact.

.PARAMETER MsappPath
    The .msapp to unpack. Defaults to the newest *.msapp in src\powerApps\.msapp\.

.PARAMETER OutputRoot
    Folder that receives one sub-folder per layout (layoutSourceCode, layoutDefault,
    layoutExperimental). Defaults to src\powerApps\.unpacked\.

.PARAMETER Layout
    One or more of SourceCode, Default, Experimental. Defaults to all three.

.PARAMETER Overwrite
    Passes --overwrite to pac so an existing layout folder is replaced.

.EXAMPLE
    .\src\scripts\pwsh\powerPlatform\CLI-UnpackCanvasLayouts.ps1 -Overwrite

.EXAMPLE
    .\src\scripts\pwsh\powerPlatform\CLI-UnpackCanvasLayouts.ps1 -Layout Default -OutputRoot "$env:TEMP\canvasReview"
#>
[CmdletBinding()]
param(
    [string]$MsappPath,
    [string]$OutputRoot,
    [ValidateSet('SourceCode', 'Default', 'Experimental')]
    [string[]]$Layout = @('SourceCode', 'Default', 'Experimental'),
    [switch]$Overwrite
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

function Get-RepoRoot {
    $dir = $PSScriptRoot
    while ($dir) {
        if ((Test-Path -LiteralPath (Join-Path $dir 'VERSION')) -and (Test-Path -LiteralPath (Join-Path $dir '.git'))) { return $dir }
        $dir = Split-Path -Parent $dir
    }
    throw 'Could not find the repository root (a folder containing VERSION and .git).'
}

function Invoke-PacUnpack([string]$Msapp, [string]$Sources, [string]$PacLayout) {
    $pacArgs = @('canvas', 'unpack', '--msapp', $Msapp, '--sources', $Sources)
    if ($PacLayout) { $pacArgs += @('--layout', $PacLayout) }
    if ($Overwrite) { $pacArgs += '--overwrite' }
    $output = & pac.exe @pacArgs 2>&1 | Out-String
    [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output }
}

function New-PatchedMsapp([string]$Source) {
    $patched = Join-Path ([IO.Path]::GetTempPath()) ("canvasUnpack_{0}.msapp" -f [guid]::NewGuid().ToString('N'))
    Copy-Item -LiteralPath $Source -Destination $patched
    $removed = [System.Collections.Generic.List[string]]::new()
    $zip = [IO.Compression.ZipFile]::Open($patched, [IO.Compression.ZipArchiveMode]::Update)
    try {
        $entry = $zip.Entries | Where-Object { $_.FullName -replace '\\', '/' -eq 'References/Templates.json' } | Select-Object -First 1
        if (-not $entry) { throw 'References\Templates.json not found in the .msapp.' }
        $entryName = $entry.FullName
        $reader = [IO.StreamReader]::new($entry.Open())
        $json = $reader.ReadToEnd(); $reader.Dispose()

        $doc = [System.Text.Json.Nodes.JsonNode]::Parse($json)
        foreach ($tpl in $doc['UsedTemplates'].AsArray()) {
            $xml = [string]$tpl['Template']
            $props = [regex]::Matches($xml, '<property\b[^>]*?(?:/>|>.*?</property>)', 'Singleline') | ForEach-Object Value
            $names = $props | ForEach-Object { ([regex]::Match($_, '\bname="([^"]+)"')).Groups[1].Value }
            $dups = $names | Group-Object | Where-Object Count -gt 1 | ForEach-Object Name
            if (-not $dups) { continue }
            foreach ($p in $props) {
                $n = ([regex]::Match($p, '\bname="([^"]+)"')).Groups[1].Value
                if ($n -in $dups -and $p -match 'disabledForFeatureGate=') {
                    $i = $xml.IndexOf($p)
                    $xml = $xml.Remove($i, $p.Length)
                    $removed.Add("$($tpl['Name']).$n")
                }
            }
            $tpl['Template'] = $xml
        }

        $entry.Delete()
        $newEntry = $zip.CreateEntry($entryName, [IO.Compression.CompressionLevel]::Optimal)
        $writer = [IO.StreamWriter]::new($newEntry.Open(), [Text.UTF8Encoding]::new($false))
        $writer.Write($doc.ToJsonString()); $writer.Dispose()
    }
    finally { $zip.Dispose() }
    [pscustomobject]@{ Path = $patched; Removed = $removed }
}

$repoRoot = Get-RepoRoot
if (-not $MsappPath) {
    $MsappPath = Get-ChildItem -LiteralPath (Join-Path $repoRoot 'src\powerApps\.msapp') -Filter '*.msapp' -File |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
    if (-not $MsappPath) { throw 'No .msapp found in src\powerApps\.msapp\. Pass -MsappPath.' }
}
$MsappPath = (Resolve-Path -LiteralPath $MsappPath).Path
if (-not $OutputRoot) { $OutputRoot = Join-Path $repoRoot 'src\powerApps\.unpacked' }
New-Item -ItemType Directory -Path $OutputRoot -Force | Out-Null

Write-Host "Unpacking $MsappPath" -ForegroundColor Cyan
$patchedMsapp = $null
try {
    foreach ($l in $Layout) {
        $target = Join-Path $OutputRoot "layout$l"
        $pacLayout = switch ($l) { 'SourceCode' { 'SourceCode' } 'Experimental' { 'Experimental' } 'Default' { $null } }
        Write-Host "`n[$l] -> $target" -ForegroundColor Cyan
        $result = Invoke-PacUnpack $MsappPath $target $pacLayout

        if ($result.ExitCode -ne 0 -and $l -ne 'SourceCode' -and $result.Output -match 'PA3999') {
            Write-Host "  PA3999 from the legacy template parser - retrying from a patched temporary copy." -ForegroundColor Yellow
            if (-not $patchedMsapp) {
                $patchedMsapp = New-PatchedMsapp $MsappPath
                Write-Host "  Removed duplicate feature-gated template properties: $($patchedMsapp.Removed -join ', ')" -ForegroundColor Yellow
            }
            if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
            $result = Invoke-PacUnpack $patchedMsapp.Path $target $pacLayout
            if ($result.ExitCode -eq 0) {
                Write-Host "  READ-ONLY reference output: do not 'pac canvas pack' this layout for import." -ForegroundColor Yellow
            }
        }

        if ($result.ExitCode -eq 0) {
            $count = @(Get-ChildItem -LiteralPath $target -Recurse -File).Count
            Write-Host "  OK ($count files)" -ForegroundColor Green
        }
        else {
            Write-Host "  FAILED (exit $($result.ExitCode))" -ForegroundColor Red
            Write-Host ($result.Output.Trim()) -ForegroundColor DarkGray
        }
    }
}
finally {
    if ($patchedMsapp -and (Test-Path -LiteralPath $patchedMsapp.Path)) { Remove-Item -LiteralPath $patchedMsapp.Path -Force }
}

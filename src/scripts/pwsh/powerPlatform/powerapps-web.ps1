#Requires -Version 7.0
<#
    Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)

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

<#
.SYNOPSIS
    Quick commands for the web-based Power Apps workflow (no desktop Power Apps Studio).

.DESCRIPTION
    Helper for maintaining the 578 EHRM Training App Canvas app from VS Code plus the
    browser-based Power Apps editor. Every path is resolved from the repository root (found by
    walking up from this script's own folder), so the script works from any current directory.

    Actions:
      status       Reports the unpacked Canvas source (src/powerApps/.unpacked/layoutDefault with
                   its *.fx.yaml count, and layoutSourceCode with its *.pa.yaml count), the .msapp
                   artifacts in src/powerApps/.msapp, and whether the Power Platform CLI (pac)
                   is available, including its version.
      package      Runs "pac canvas pack" on src/powerApps/.unpacked/layoutDefault and writes
                   dist/release/578EHRMTrainingApp.msapp (dist/ is git-ignored), then prints the
                   import steps for make.powerapps.com.
      open-portal  Opens https://make.powerapps.com with a short web-workflow reminder.
      open-source  Opens src/powerApps/.unpacked/layoutDefault in VS Code ("code" CLI).
      help         Lists the actions (default).

    Never edit files inside src/powerApps/.unpacked/ by hand - it is raw "pac canvas unpack"
    output and is treated as read-only evidence by the repository's Copilot skills.

.PARAMETER Action
    One of: status, package, open-portal, open-source, help. Positional, so
    "powerapps-web.ps1 status" and "powerapps-web.ps1 -Action status" are equivalent.

.EXAMPLE
    .\src\scripts\pwsh\powerPlatform\powerapps-web.ps1 -Action status

.EXAMPLE
    .\src\scripts\pwsh\powerPlatform\powerapps-web.ps1 package

.NOTES
    Location  : src/scripts/pwsh/powerPlatform/powerapps-web.ps1
    Called by : .vscode/tasks.json -> "Power Apps: Status overview"
    Requires  : PowerShell 7, Power Platform CLI (pac) for "package", VS Code CLI for "open-source".
    Changes   : v1.3.8 - repository-root anchored paths (was ./src relative to the current
                directory), layoutSourceCode reporting, reliable pac version detection,
                current pac install link, pac canvas download in the workflow text.
#>
param(
    [Parameter(Position = 0)]
    [ValidateSet('package', 'open-portal', 'open-source', 'help', 'status')]
    [string]$Action = 'help'
)

function Get-RepoRoot {
    # Walks up from this script's folder to the first folder holding both VERSION and .git.
    $dir = $PSScriptRoot
    while ($dir) {
        if ((Test-Path -LiteralPath (Join-Path $dir 'VERSION')) -and (Test-Path -LiteralPath (Join-Path $dir '.git'))) { return $dir }
        $parent = Split-Path -Path $dir -Parent
        if (-not $parent -or $parent -eq $dir) { break }
        $dir = $parent
    }
    throw "Could not find the repository root (a folder containing VERSION and .git) above '$PSScriptRoot'."
}

$RepoRoot = Get-RepoRoot
$PowerAppsDir = Join-Path $RepoRoot 'src\powerApps'
$LayoutDefault = Join-Path $PowerAppsDir '.unpacked\layoutDefault'
$LayoutSourceCode = Join-Path $PowerAppsDir '.unpacked\layoutSourceCode'
$MsappDir = Join-Path $PowerAppsDir '.msapp'
$ReleaseMsapp = Join-Path $RepoRoot 'dist\release\578EHRMTrainingApp.msapp'
$ScriptCommand = '.\src\scripts\pwsh\powerPlatform\powerapps-web.ps1'

# Colors for output
$Green = 'Green'
$Yellow = 'Yellow'
$Cyan = 'Cyan'
$Red = 'Red'
$White = 'White'

function Get-PacVersion {
    # "pac" with no arguments prints a banner that contains "Version: x.y.z+build".
    if (-not (Get-Command pac -ErrorAction SilentlyContinue)) { return $null }
    $banner = (& pac 2>&1 | Out-String)
    if ($banner -match 'Version:\s*(\S+)') { return $Matches[1] }
    return 'unknown'
}

function Show-PowerAppsStatus {
    Write-Host "🎨 Power Apps Web Development Status" -ForegroundColor $Green
    Write-Host "   Repository: $RepoRoot" -ForegroundColor $Cyan
    Write-Host ""

    if (Test-Path -LiteralPath $LayoutDefault) {
        $fxCount = @(Get-ChildItem -LiteralPath $LayoutDefault -Recurse -Filter '*.fx.yaml' -File).Count
        Write-Host "✅ Source (Default layout): $LayoutDefault" -ForegroundColor $Green
        Write-Host "   📄 Contains $fxCount .fx.yaml files" -ForegroundColor $Cyan
    }
    else {
        Write-Host "❌ Source (Default layout) not found: $LayoutDefault" -ForegroundColor $Red
    }

    if (Test-Path -LiteralPath $LayoutSourceCode) {
        $paCount = @(Get-ChildItem -LiteralPath $LayoutSourceCode -Recurse -Filter '*.pa.yaml' -File).Count
        Write-Host "✅ Source (SourceCode layout): $LayoutSourceCode" -ForegroundColor $Green
        Write-Host "   📄 Contains $paCount .pa.yaml files" -ForegroundColor $Cyan
    }
    else {
        Write-Host "⚠️  Source (SourceCode layout) not found: $LayoutSourceCode" -ForegroundColor $Yellow
    }

    if (Test-Path -LiteralPath $MsappDir) {
        $msappFiles = @(Get-ChildItem -LiteralPath $MsappDir -Filter '*.msapp' -File)
        Write-Host "✅ .msapp artifact folder: $MsappDir" -ForegroundColor $Green
        Write-Host "   📦 Contains $($msappFiles.Count) .msapp file(s)" -ForegroundColor $Cyan
        foreach ($file in $msappFiles) {
            Write-Host ("      - {0} ({1} MB, {2})" -f $file.Name, [math]::Round($file.Length / 1MB, 2), $file.LastWriteTime) -ForegroundColor $Cyan
        }
    }
    else {
        Write-Host "❌ .msapp artifact folder not found: $MsappDir" -ForegroundColor $Red
    }

    $pacVersion = Get-PacVersion
    if ($pacVersion) {
        Write-Host "✅ Power Platform CLI available" -ForegroundColor $Green
        Write-Host "   🔧 Version: $pacVersion" -ForegroundColor $Cyan
    }
    else {
        Write-Host "❌ Power Platform CLI (pac) not found on PATH or as a profile shim" -ForegroundColor $Red
        Write-Host "   💡 Install: https://aka.ms/PowerPlatformCLI" -ForegroundColor $Yellow
    }

    Write-Host ""
}

function Invoke-PackageApp {
    Write-Host "📦 Packaging Power App for Web Upload" -ForegroundColor $Green
    Write-Host ""

    if (-not (Test-Path -LiteralPath $LayoutDefault)) {
        Write-Host "❌ Source path not found: $LayoutDefault" -ForegroundColor $Red
        return
    }
    if (-not (Get-Command pac -ErrorAction SilentlyContinue)) {
        Write-Host "❌ Power Platform CLI (pac) not found. Install: https://aka.ms/PowerPlatformCLI" -ForegroundColor $Red
        return
    }

    $outputDir = Split-Path -Path $ReleaseMsapp -Parent
    if (-not (Test-Path -LiteralPath $outputDir)) {
        New-Item -Path $outputDir -ItemType Directory -Force | Out-Null
        Write-Host "📁 Created release directory: $outputDir" -ForegroundColor $Cyan
    }

    Write-Host "🔧 Running: pac canvas pack --sources '$LayoutDefault' --msapp '$ReleaseMsapp'" -ForegroundColor $Cyan

    try {
        pac canvas pack --sources $LayoutDefault --msapp $ReleaseMsapp

        if (Test-Path -LiteralPath $ReleaseMsapp) {
            $fileInfo = Get-Item -LiteralPath $ReleaseMsapp
            Write-Host ""
            Write-Host "✅ App packaged successfully!" -ForegroundColor $Green
            Write-Host "   📦 File: $ReleaseMsapp" -ForegroundColor $Cyan
            Write-Host "   📊 Size: $([math]::Round($fileInfo.Length / 1MB, 2)) MB" -ForegroundColor $Cyan
            Write-Host "   📅 Created: $($fileInfo.LastWriteTime)" -ForegroundColor $Cyan
            Write-Host ""
            Write-Host "🌐 Next Steps:" -ForegroundColor $Yellow
            Write-Host "   1. Open Power Apps portal: https://make.powerapps.com" -ForegroundColor $White
            Write-Host "   2. Click 'Apps' → 'Import canvas app'" -ForegroundColor $White
            Write-Host "   3. Upload the .msapp file created above" -ForegroundColor $White
            Write-Host "   4. Test your changes in the web editor" -ForegroundColor $White
        }
        else {
            Write-Host "❌ Packaging failed - output file not created" -ForegroundColor $Red
        }
    }
    catch {
        Write-Host "❌ Packaging failed: $($_.Exception.Message)" -ForegroundColor $Red
    }
}

function Open-PowerAppsPortal {
    Write-Host "🌐 Opening Power Apps Web Portal" -ForegroundColor $Green
    Write-Host ""
    Write-Host "📋 Web Workflow Reminder:" -ForegroundColor $Yellow
    Write-Host "  1. Import canvas app (if uploading new .msapp)" -ForegroundColor $White
    Write-Host "  2. Edit and test in web editor" -ForegroundColor $White
    Write-Host "  3. Save and publish when satisfied with changes" -ForegroundColor $White
    Write-Host "  4. Download the published .msapp (pac canvas download) and unpack it for source control" -ForegroundColor $White
    Write-Host ""

    try {
        Start-Process 'https://make.powerapps.com'
        Write-Host "✅ Power Apps portal opened in default browser" -ForegroundColor $Green
    }
    catch {
        Write-Host "❌ Failed to open browser: $($_.Exception.Message)" -ForegroundColor $Red
        Write-Host "💡 Manually navigate to: https://make.powerapps.com" -ForegroundColor $Yellow
    }
}

function Open-SourceCode {
    Write-Host "📁 Opening Power App Source Code" -ForegroundColor $Green

    if (-not (Test-Path -LiteralPath $LayoutDefault)) {
        Write-Host "❌ Source code not found: $LayoutDefault" -ForegroundColor $Red
        return
    }
    if (-not (Get-Command code -ErrorAction SilentlyContinue)) {
        Write-Host "❌ VS Code CLI ('code') not found on PATH" -ForegroundColor $Red
        Write-Host "💡 Manually open: $LayoutDefault" -ForegroundColor $Yellow
        return
    }

    try {
        code $LayoutDefault
        Write-Host "✅ Source code opened in VS Code" -ForegroundColor $Green
        Write-Host "   📂 Path: $LayoutDefault" -ForegroundColor $Cyan
    }
    catch {
        Write-Host "❌ Failed to open VS Code: $($_.Exception.Message)" -ForegroundColor $Red
        Write-Host "💡 Manually open: $LayoutDefault" -ForegroundColor $Yellow
    }
}

function Show-Help {
    Write-Host "🎨 Power Apps Web Development Helper" -ForegroundColor $Green
    Write-Host ""
    Write-Host "📋 Available Commands (run from any folder):" -ForegroundColor $Yellow
    Write-Host "  $ScriptCommand package      📦 Package source code to .msapp" -ForegroundColor $Cyan
    Write-Host "  $ScriptCommand open-portal  🌐 Open Power Apps web portal" -ForegroundColor $Cyan
    Write-Host "  $ScriptCommand open-source  📁 Open source code in VS Code" -ForegroundColor $Cyan
    Write-Host "  $ScriptCommand status       📊 Show development status" -ForegroundColor $Cyan
    Write-Host "  $ScriptCommand help         ❓ Show this help message" -ForegroundColor $Cyan
    Write-Host ""
    Write-Host "🔄 Web Development Workflow:" -ForegroundColor $Yellow
    Write-Host "  1. Edit source (.fx.yaml files) → VS Code" -ForegroundColor $White
    Write-Host "  2. Package to .msapp → 'package' command" -ForegroundColor $White
    Write-Host "  3. Upload to web → 'open-portal' command" -ForegroundColor $White
    Write-Host "  4. Test in browser → Power Apps web editor" -ForegroundColor $White
    Write-Host "  5. Download & unpack → pac canvas download --name <app> + pac canvas unpack" -ForegroundColor $White
    Write-Host ""
    Write-Host "⚠️  Web-Only Limitations:" -ForegroundColor $Red
    Write-Host "  • No direct save from web to source control" -ForegroundColor $White
    Write-Host "  • .msapp import into the environment is a manual portal step" -ForegroundColor $White
    Write-Host "  • Desktop Power Apps Studio unavailable" -ForegroundColor $White
    Write-Host ""
}

# Main script logic
switch ($Action) {
    'package' { Invoke-PackageApp }
    'open-portal' { Open-PowerAppsPortal }
    'open-source' { Open-SourceCode }
    'status' { Show-PowerAppsStatus }
    default { Show-Help }
}

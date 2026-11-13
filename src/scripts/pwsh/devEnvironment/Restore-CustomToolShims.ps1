#Requires -Version 5.1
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
    Adds PowerShell profile shims for user-scope tool installs that are not on PATH, without
    overwriting the rest of your profile.

.DESCRIPTION
    VA-managed machines often require developer tools to be installed in user scope (or as WinGet
    portable packages), which leaves them off the default PATH. This script finds such tools and
    writes a one-line alias for each of them into a clearly delimited, script-managed block at the
    end of your PowerShell profile:

        # >>> 578-EHRM managed tool shims (Restore-CustomToolShims.ps1) >>>
        Set-Alias -Name 7z -Value "$env:USERPROFILE\7-Zip\7za.exe"
        # <<< 578-EHRM managed tool shims <<<

    The shims are aliases, not wrapper functions: an alias makes PowerShell run the executable
    itself, so arguments reach the tool exactly as typed. A wrapper function such as
    function gh { & "...\gh.exe" @args } receives a comma list like --json number,title as an
    array and passes it on as separate arguments, which the tool rejects.

    For every tool in the catalog (dotnet, 7z, node, npm, npx, gh, docker, pac) the script:
      * SKIPS the tool when your profile already defines a function or alias with that name
        outside the managed block - your own definitions always win;
      * SKIPS the tool when it already resolves as an application on PATH;
      * otherwise checks the known install locations (legacy %USERPROFILE% folders, WinGet
        package folders, the Power Platform VS Code extension) and adds a shim for the first
        executable that exists;
      * reports tools that are not installed anywhere it knows about.

    Everything outside the managed block is preserved byte-for-byte (including the file's BOM).
    A timestamped backup (<profile>.backup_yyyyMMdd_HHmmss) is written before any change, the
    profile is only written when its content would actually change, and -WhatIf previews the
    result without writing anything.

    History: up to v1.3.7 this script REPLACED the entire profile with a fixed block whose
    hard-coded tool paths no longer exist on current machines (and the VS Code worktree task ran
    it automatically). That destructive behavior was removed in v1.3.8, which also writes the shims
    as aliases; function-style lines left in the managed block by an earlier run are replaced the
    next time the script runs.

.PARAMETER ProfilePath
    Profile file to update. Defaults to the current user / current host profile of the
    PowerShell edition running the script ($PROFILE.CurrentUserCurrentHost).

.PARAMETER Remove
    Remove the managed block (and nothing else) from the profile.

.PARAMETER NoPause
    Never wait for Enter at the end. Without it the script pauses only when it was launched by
    double-click from File Explorer, so the window stays open long enough to read the result.

.EXAMPLE
    .\src\scripts\pwsh\devEnvironment\Restore-CustomToolShims.ps1 -WhatIf
    Shows what would be written, without touching the profile.

.EXAMPLE
    .\src\scripts\pwsh\devEnvironment\Restore-CustomToolShims.ps1
    Refreshes the managed shim block (adds it if missing, removes it if no shims are needed).

.EXAMPLE
    .\src\scripts\pwsh\devEnvironment\Restore-CustomToolShims.ps1 -Remove
    Deletes the managed shim block from the profile.

.NOTES
    Location : src/scripts/pwsh/devEnvironment/Restore-CustomToolShims.ps1
    Called by: Ensure-DevProfile.ps1 -RestoreShims (opt-in only)
    After a change, open a NEW terminal (or dot-source your profile) to pick up the shims.
    WinGet package paths contain version numbers; re-run this script after upgrading a tool.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ProfilePath = $PROFILE.CurrentUserCurrentHost,
    [switch]$Remove,
    [switch]$NoPause
)

$ErrorActionPreference = 'Stop'

$beginMarker = '# >>> 578-EHRM managed tool shims (Restore-CustomToolShims.ps1) >>>'
$endMarker = '# <<< 578-EHRM managed tool shims <<<'
$blockPattern = '(?s)(\r?\n)?' + [regex]::Escape($beginMarker) + '.*?' + [regex]::Escape($endMarker) + '[ \t]*(\r?\n)?'

function Test-LaunchedFromExplorer {
    try {
        $parentId = (Get-CimInstance -ClassName Win32_Process -Filter "ProcessId=$PID" -ErrorAction Stop).ParentProcessId
        return ((Get-Process -Id $parentId -ErrorAction Stop).ProcessName -eq 'explorer')
    }
    catch { return $false }
}

function Get-WinGetPackageFile {
    # Newest file named $FileName (max 2 folders deep) inside WinGet package folders matching $PackagePattern.
    param([string]$PackagePattern, [string]$FileName)
    $root = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
    if (-not (Test-Path -LiteralPath $root)) { return $null }
    Get-ChildItem -LiteralPath $root -Directory -Filter $PackagePattern -ErrorAction SilentlyContinue |
        ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -Recurse -Depth 2 -File -Filter $FileName -ErrorAction SilentlyContinue } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1 -ExpandProperty FullName
}

function Test-ProfileDefinition {
    # True when the user-owned part of the profile defines a function or alias called $Name.
    param([string]$Text, [string]$Name)
    $n = [regex]::Escape($Name)
    return ($Text -match "(?im)^\s*function\s+(global:|script:)?$n(\s|\{|\(|$)") -or
           ($Text -match "(?im)^\s*(Set|New)-Alias\s+(-Name\s+)?['""]?$n['""]?(\s|$)")
}

$userHome = $env:USERPROFILE
$catalog = @(
    @{ Name = 'dotnet'; Candidates = { @("$userHome\.dotnet\dotnet.exe") } }
    @{ Name = '7z';     Candidates = { @("$userHome\7-Zip\7za.exe", "$userHome\7-Zip\7z.exe", "$env:ProgramFiles\7-Zip\7z.exe") } }
    @{ Name = 'node';   Candidates = { @("$userHome\nodejs\node.exe", (Get-WinGetPackageFile 'OpenJS.NodeJS*' 'node.exe')) } }
    @{ Name = 'npm';    Candidates = { @("$userHome\nodejs\npm.cmd", (Get-WinGetPackageFile 'OpenJS.NodeJS*' 'npm.cmd')) } }
    @{ Name = 'npx';    Candidates = { @("$userHome\nodejs\npx.cmd", (Get-WinGetPackageFile 'OpenJS.NodeJS*' 'npx.cmd')) } }
    @{ Name = 'gh';     Candidates = { @("$userHome\gh\bin\gh.exe", (Get-WinGetPackageFile 'GitHub.cli*' 'gh.exe')) } }
    @{ Name = 'docker'; Candidates = { @("$userHome\docker\docker.exe", (Get-WinGetPackageFile 'Docker.DockerCLI*' 'docker.exe')) } }
    @{ Name = 'pac';    Candidates = { @("$userHome\.dotnet\tools\pac.exe", "$env:APPDATA\Code\User\globalStorage\microsoft-isvexptools.powerplatform-vscode\pac\tools\pac.exe") } }
)

Write-Host ''
Write-Host '========================================' -ForegroundColor Cyan
Write-Host '  Custom Tool Shims (managed block)' -ForegroundColor Cyan
Write-Host '========================================' -ForegroundColor Cyan
Write-Host "Profile: $ProfilePath"
Write-Host ''

# Read the profile exactly as stored so everything outside the managed block round-trips unchanged.
$profileExists = Test-Path -LiteralPath $ProfilePath
$originalText = ''
$hasBom = $false
if ($profileExists) {
    $bytes = [System.IO.File]::ReadAllBytes($ProfilePath)
    $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    $originalText = [System.Text.Encoding]::UTF8.GetString($bytes, $(if ($hasBom) { 3 } else { 0 }), $bytes.Length - $(if ($hasBom) { 3 } else { 0 }))
}
$blockExists = [regex]::IsMatch($originalText, $blockPattern)
$userText = [regex]::Replace($originalText, $blockPattern, [Environment]::NewLine)
$newline = if ($originalText -match "`r`n" -or -not $profileExists) { "`r`n" } else { "`n" }

$shimLines = New-Object System.Collections.Generic.List[string]
if (-not $Remove) {
    Write-Host 'Checking tools...' -ForegroundColor Yellow
    foreach ($tool in $catalog) {
        $name = $tool.Name
        if (Test-ProfileDefinition -Text $userText -Name $name) {
            Write-Host ("  = {0,-7} defined by your profile (left as is)" -f $name) -ForegroundColor DarkGray
            continue
        }
        $onPath = Get-Command -Name $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($onPath) {
            Write-Host ("  = {0,-7} already on PATH: {1}" -f $name, $onPath.Source) -ForegroundColor DarkGray
            continue
        }
        $found = & $tool.Candidates | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) } | Select-Object -First 1
        if (-not $found) {
            Write-Host ("  x {0,-7} not installed in any known location" -f $name) -ForegroundColor Red
            continue
        }
        # Store paths under the user profile relative to $env:USERPROFILE so they survive a profile rename.
        $pathExpression = if ($found.StartsWith($userHome, [System.StringComparison]::OrdinalIgnoreCase)) {
            '$env:USERPROFILE' + $found.Substring($userHome.Length)
        }
        else { $found }
        $shimLines.Add(('Set-Alias -Name {0} -Value "{1}"' -f $name, $pathExpression))
        Write-Host ("  + {0,-7} shim -> {1}" -f $name, $found) -ForegroundColor Green
    }
    Write-Host ''
}

# Compare shim lines (not the timestamp comment) so an up-to-date profile is never rewritten.
$existingShims = @()
if ($blockExists) {
    $existingBlock = [regex]::Match($originalText, $blockPattern).Value
    # Older runs wrote wrapper functions; matching both forms lets a re-run convert them to aliases.
    $existingShims = @($existingBlock -split '\r?\n' | Where-Object { $_ -like 'Set-Alias *' -or $_ -like 'function *' })
}
$unchanged = if ($Remove) { -not $blockExists } else { (@($shimLines) -join "`n") -ceq ($existingShims -join "`n") }

if ($unchanged) {
    $reason = if ($Remove) { 'no managed block to remove' }
    elseif ($shimLines.Count -gt 0) { 'the managed block is already current' }
    else { 'every tool is already provided by your profile or PATH' }
    Write-Host "No change needed ($reason). The profile was not written." -ForegroundColor Green
}
elseif ($PSCmdlet.ShouldProcess($ProfilePath, $(if ($Remove) { 'Remove managed tool-shim block' } else { 'Write managed tool-shim block' }))) {
    if ($profileExists) {
        $backupPath = "$ProfilePath.backup_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
        Copy-Item -LiteralPath $ProfilePath -Destination $backupPath -Force
        Write-Host "  Backup saved: $backupPath" -ForegroundColor Green
    }
    else {
        New-Item -ItemType Directory -Path (Split-Path -Path $ProfilePath -Parent) -Force | Out-Null
    }

    # User-owned text stays untouched; the managed block (if still needed) is rewritten at the end.
    $newText = $userText.TrimEnd("`r", "`n")
    if ($shimLines.Count -gt 0) {
        $block = @(
            $beginMarker
            "# Generated $(Get-Date -Format 'yyyy-MM-dd HH:mm') by src/scripts/pwsh/devEnvironment/Restore-CustomToolShims.ps1."
            '# Re-run that script to refresh these paths, or run it with -Remove to delete this block.'
        ) + $shimLines.ToArray() + @($endMarker)
        $newText = if ($newText) { $newText + $newline + $newline } else { '' }
        $newText += ($block -join $newline)
    }
    if ($newText) { $newText += $newline }

    $encoding = New-Object System.Text.UTF8Encoding($hasBom -or -not $profileExists)
    [System.IO.File]::WriteAllText($ProfilePath, $newText, $encoding)
    $verb = if ($Remove -or $shimLines.Count -eq 0) { 'removed from' } else { 'written to' }
    Write-Host "  Managed block $verb $ProfilePath" -ForegroundColor Green
    Write-Host '  Open a NEW terminal (or dot-source your profile) to use the updated shims.' -ForegroundColor Yellow
}

if (-not $NoPause -and (Test-LaunchedFromExplorer)) {
    Read-Host 'Press Enter to exit' | Out-Null
}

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
    Checks that this terminal session has the developer tools the repository scripts rely on.

.DESCRIPTION
    Session bootstrap for the 578 EHRM Training App workspace. It is wired to the VS Code task
    "Setup: Ensure dev profile & tool shims", which runs automatically whenever a worktree is
    created (including agent sessions). For that reason it never prompts, never pauses, always
    finishes successfully, and never modifies your PowerShell profile unless you pass -RestoreShims.

    1. Profile - when this script is DOT-SOURCED into a session that was started with -NoProfile,
       it loads your PowerShell profile into that session so the user-scope tool shims it defines
       (pac, 7z, node, gh, ...) become available. A normal invocation (& or -File) cannot change
       the caller's session, so in that case the script only reports where the profile is.
    2. Tools - reports whether each tool used by the repository scripts resolves in this session
       and what it resolves to (application path, or a function shim from your profile).
    3. Shims (opt-in) - -RestoreShims also runs Restore-CustomToolShims.ps1, which adds shims only
       for installed-but-unresolvable tools inside a clearly delimited managed block of your
       profile. Nothing outside that block is ever changed.

.PARAMETER RestoreShims
    Also run Restore-CustomToolShims.ps1 (non-destructive, managed-block update of your profile).

.PARAMETER PassThru
    Emit one object per tool (Name, Found, CommandType, Source, UsedBy) for further scripting.

.EXAMPLE
    . .\src\scripts\pwsh\devEnvironment\Ensure-DevProfile.ps1
    Dot-sourced: loads your profile into a -NoProfile session, then reports tool availability.

.EXAMPLE
    .\src\scripts\pwsh\devEnvironment\Ensure-DevProfile.ps1 -RestoreShims
    Reports tool availability, then refreshes the managed tool-shim block in your profile.

.NOTES
    Location  : src/scripts/pwsh/devEnvironment/Ensure-DevProfile.ps1
    Called by : .vscode/tasks.json -> "Setup: Ensure dev profile & tool shims"
    Changes   : v1.3.8 - no longer rewrites the profile on every run; tool report added;
                profile load only happens when it can actually take effect (dot-sourced).
    History   : see the component history table in src/scripts/README.md.
#>
[CmdletBinding()]
param(
    [switch]$RestoreShims,
    [switch]$PassThru
)

# -- 1. Profile ---------------------------------------------------------------------------
# Loading the profile only helps when this script runs in the caller's scope (dot-sourced)
# AND the host was started without its profile; otherwise the profile is already loaded.
$ensureDevProfileDotSourced = $MyInvocation.InvocationName -eq '.'
$ensureDevProfileNoProfile = @([Environment]::GetCommandLineArgs() |
        Where-Object { $_ -match '^-nop(r(o(f(i(l(e)?)?)?)?)?)?$' }).Count -gt 0

if (-not (Test-Path -LiteralPath $PROFILE)) {
    Write-Warning "PowerShell profile not found at: $PROFILE"
}
elseif ($ensureDevProfileDotSourced -and $ensureDevProfileNoProfile) {
    . $PROFILE
    Write-Host "[profile] Loaded into this session: $PROFILE" -ForegroundColor Green
}
elseif ($ensureDevProfileNoProfile) {
    Write-Host "[profile] This session was started with -NoProfile. Dot-source this script to load: $PROFILE" -ForegroundColor Yellow
}
else {
    Write-Host "[profile] Already loaded by this host: $PROFILE" -ForegroundColor DarkGray
}
Remove-Variable -Name ensureDevProfileDotSourced, ensureDevProfileNoProfile -ErrorAction SilentlyContinue

# -- 2. Tool report (child scope, so nothing leaks into a dot-sourcing session) ------------
& {
    param([bool]$EmitObjects)

    $tools = @(
        [pscustomobject]@{ Name = 'pwsh';    UsedBy = 'every script (PowerShell 7)';                 Hint = 'https://aka.ms/powershell' }
        [pscustomobject]@{ Name = 'git';     UsedBy = 'git hooks, release scripts';                  Hint = 'Git for Windows' }
        [pscustomobject]@{ Name = 'gh';      UsedBy = 'release + mirror scripts (docs/release-notes)'; Hint = 'GitHub CLI (winget install GitHub.cli)' }
        [pscustomobject]@{ Name = 'pac';     UsedBy = 'powerapps-web, CLI-FilterCanvasApps';          Hint = 'https://aka.ms/PowerPlatformCLI' }
        [pscustomobject]@{ Name = 'python';  UsedBy = 'local Python tools (src/scripts/python/local)'; Hint = 'Python 3 + a venv under %USERPROFILE%\.venvs' }
        [pscustomobject]@{ Name = 'node';    UsedBy = 'vendored Power Platform skills installer';     Hint = 'Node.js LTS' }
        [pscustomobject]@{ Name = '7z';      UsedBy = 'backupProject (zip integrity test)';           Hint = '7-Zip (user-scope install + profile shim)' }
        [pscustomobject]@{ Name = 'code';    UsedBy = 'powerapps-web -Action open-source';            Hint = 'VS Code "code" CLI' }
        [pscustomobject]@{ Name = 'copilot'; UsedBy = 'planned one-click canvas-app sync script'; Hint = 'GitHub Copilot CLI' }
    )

    Write-Host ''
    Write-Host 'Developer tool check' -ForegroundColor Cyan
    $missing = 0
    $results = foreach ($tool in $tools) {
        $command = Get-Command -Name $tool.Name -ErrorAction SilentlyContinue | Select-Object -First 1
        $source = if (-not $command) { '' }
        elseif ($command.CommandType -eq 'Application') { $command.Source }
        else { "$($command.CommandType) (profile shim or module)" }

        if ($command) {
            Write-Host ('  [OK]      {0,-8} {1}' -f $tool.Name, $source) -ForegroundColor Green
        }
        else {
            $missing++
            Write-Host ('  [MISSING] {0,-8} used by {1} -- install: {2}' -f $tool.Name, $tool.UsedBy, $tool.Hint) -ForegroundColor Yellow
        }

        [pscustomobject]@{
            Name        = $tool.Name
            Found       = [bool]$command
            CommandType = if ($command) { "$($command.CommandType)" } else { $null }
            Source      = $source
            UsedBy      = $tool.UsedBy
        }
    }

    if ($missing -eq 0) {
        Write-Host '  All tools resolve in this session.' -ForegroundColor Green
    }
    else {
        Write-Host "  $missing tool(s) do not resolve. Scripts that need them will fail; see the hints above." -ForegroundColor Yellow
        Write-Host '  If a tool is installed in user scope, run this script with -RestoreShims.' -ForegroundColor Yellow
    }
    if ($EmitObjects) { $results }
} $PassThru.IsPresent

# -- 3. Optional, non-destructive shim refresh ----------------------------------------------
if ($RestoreShims) {
    $shimScript = Join-Path $PSScriptRoot 'Restore-CustomToolShims.ps1'
    if (Test-Path -LiteralPath $shimScript) {
        & $shimScript -NoPause
    }
    else {
        Write-Warning "Restore-CustomToolShims.ps1 not found next to this script: $shimScript"
    }
}

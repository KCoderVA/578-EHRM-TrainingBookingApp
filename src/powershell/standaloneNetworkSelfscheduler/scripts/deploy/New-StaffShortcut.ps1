# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: creates the Windows shortcut (.lnk) staff double-click to open the scheduler.
.DESCRIPTION
  The shortcut runs <share>\launcher\Launch-EHRM-Scheduler.bat minimized. Drive letters differ between PCs, so a
  mapped drive (S:\...) is converted to its UNC path (\\server\share\...) unless -KeepDriveLetter is given.
  By default the shortcut is written to the share root, from where it can be e-mailed, copied to desktops, or
  deployed by IT (GPO / Intune). -Desktop also puts a copy on this user's desktop for testing.
.EXAMPLE
  .\New-StaffShortcut.ps1 -ShareRoot 'S:\Informatics\EHRMScheduler_B' -Desktop
.NOTES
  Version 0.3.0. Windows only (WScript.Shell COM object).
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ShareRoot,
    [string]$Name = 'EHRM Class Scheduler',
    [string]$OutDir,
    [string]$IconLocation,
    [switch]$Desktop,
    [switch]$KeepDriveLetter
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../common/DevCommon.ps1')
if (-not (Test-DevIsWindows)) { throw 'Shortcuts can only be created on Windows.' }
$ShareRoot = Resolve-DevShareRoot -ShareRoot $ShareRoot -MustExist

function ConvertTo-UncPath {
    param([Parameter(Mandatory)][string]$Path)
    if ($Path -notmatch '^([A-Za-z]):(\\.*)?$') { return $Path }
    $drive = $Matches[1].ToUpperInvariant() + ':'
    $rest = ''; if ($Matches[2]) { $rest = $Matches[2] }
    $unc = $null
    try { $unc = (Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$drive'" -ErrorAction Stop).ProviderName } catch { }
    if (-not $unc) { try { $unc = (Get-PSDrive -Name $drive.TrimEnd(':') -ErrorAction Stop).DisplayRoot } catch { } }
    if (-not $unc) { Write-Warning "$drive is not a mapped network drive here; the shortcut keeps the drive letter."; return $Path }
    return ($unc.TrimEnd('\') + $rest)
}

$root = $ShareRoot
if (-not $KeepDriveLetter) { $root = ConvertTo-UncPath -Path $ShareRoot }
$bat = Join-Path $root 'launcher\Launch-EHRM-Scheduler.bat'
if (-not (Test-Path -LiteralPath $bat)) { throw "Launcher not found: $bat (run Publish-ToShare.ps1 first)." }

$targets = @()
if ($OutDir) { $targets += $OutDir } else { $targets += $ShareRoot }
if ($Desktop) { $targets += [Environment]::GetFolderPath('Desktop') }

$shell = New-Object -ComObject WScript.Shell
foreach ($dir in $targets) {
    $lnk = Join-Path $dir ($Name + '.lnk')
    if (-not $PSCmdlet.ShouldProcess($lnk, "create shortcut to $bat")) { continue }
    $s = $shell.CreateShortcut($lnk)
    $s.TargetPath = $bat
    $s.WorkingDirectory = Split-Path -Parent $bat
    $s.WindowStyle = 7
    $s.Description = 'Register for EHRM Learning Lab classes'
    if ($IconLocation) { $s.IconLocation = $IconLocation }
    $s.Save()
    Write-Host "Created $lnk -> $bat"
}
[void][Runtime.InteropServices.Marshal]::ReleaseComObject($shell)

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
    Creates a timestamped, integrity-tested .zip backup of the whole project folder in archive\backup\.

.DESCRIPTION
    1. Locates the repository root by walking up from this script's folder (works from any
       current directory and survives future folder moves).
    2. Prints the resolved paths, then waits -DelaySeconds (default 15) so you can press Ctrl+C.
    3. Streams every file in the project - including hidden items such as .git and all
       git-ignored, local-only content - into a temporary zip in %TEMP% using the built-in .NET
       ZipArchive engine (the same engine Compress-Archive uses) at "Fastest" compression.
       archive\backup\ itself is EXCLUDED, so a new backup never contains the older backups.
       Files that cannot be read (for example locked by another process) are skipped and listed.
    4. Tests the temporary zip ("7z t" when 7-Zip is available, otherwise a full .NET read of
       every entry), creates archive\backup\ if needed, moves the zip there as
       <yyyy.MM.dd-HH.mm.ss>_GHEC-US-Repo.zip, and tests it again.
    5. Prints a SUCCESS / FAILED summary and exits 0 on success, 1 on failure.

    The backups include local-only and potentially sensitive content (archive\, data exports,
    tokens in local logs): keep them local and never share or commit them.

.PARAMETER DelaySeconds
    Seconds to wait (Ctrl+C to cancel) after printing the paths. 0 skips the wait. Default 15.

.PARAMETER DryRun
    Count the files and bytes that would be included and excluded, then exit without writing.

.EXAMPLE
    .\src\scripts\pwsh\repoMaintenance\backupProject.ps1

.EXAMPLE
    .\src\scripts\pwsh\repoMaintenance\backupProject.ps1 -DryRun -DelaySeconds 0

.NOTES
    Location : src/scripts/pwsh/repoMaintenance/backupProject.ps1
    Output   : archive\backup\ (git-ignored, local-only)
    Requires : PowerShell 7; 7-Zip ("7z" on PATH or as a profile shim) is optional (integrity test).
    Changes  : v1.3.8 - excludes archive\backup\ (each backup used to re-zip every earlier backup),
               creates archive\backup\ before moving (a missing folder used to turn the zip into a
               file named "backup"), removed the impossible "move a zip that was never created"
               branch, includes hidden files explicitly, skips + reports unreadable files,
               -DryRun / -DelaySeconds / exit codes, root found by walking up to VERSION + .git.
#>
[CmdletBinding()]
param(
    [ValidateRange(0, 600)]
    [int]$DelaySeconds = 15,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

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

function Test-ZipIntegrity {
    param([string]$Path)
    if (Get-Command 7z -ErrorAction SilentlyContinue) {
        & 7z t $Path | Out-Null
        return ($LASTEXITCODE -eq 0)
    }
    # No 7-Zip: read every entry end-to-end; truncated or corrupt data throws.
    try {
        $zipRead = [System.IO.Compression.ZipFile]::OpenRead($Path)
        try {
            foreach ($entry in $zipRead.Entries) {
                $stream = $entry.Open()
                try { $stream.CopyTo([System.IO.Stream]::Null) } finally { $stream.Dispose() }
            }
        }
        finally { $zipRead.Dispose() }
        return $true
    }
    catch { return $false }
}

#################################################################################
$Timestamp = Get-Date -Format 'yyyy.MM.dd-HH.mm.ss'
    ## e.g. "2026.07.16-11.12.43"
$ProjectPath = Get-RepoRoot
    ## e.g. "S:\...\App Programing\578-EHRM-TrainingSchedulerApp"
$NetworkDrivePath = Split-Path (Split-Path $ProjectPath -Parent) -Parent
    ## e.g. "S:\Informatics\Data Team\Coder - Informatics"
$ProjectTypeName = Split-Path (Split-Path $ProjectPath -Parent) -Leaf
    ## e.g. "App Programing"
$ProjectName = Split-Path -Path $ProjectPath -Leaf
    ## e.g. "578-EHRM-TrainingSchedulerApp"
$ArchiveFileName = "${Timestamp}_GHEC-US-Repo.zip"
    ## e.g. "2026.07.16-11.16.30_GHEC-US-Repo.zip"
$ArchiveFolderPath = Join-Path -Path $ProjectPath -ChildPath 'archive\backup'
    ## e.g. "S:\...\578-EHRM-TrainingSchedulerApp\archive\backup"
$ArchiveFullPath = Join-Path -Path $ArchiveFolderPath -ChildPath $ArchiveFileName
$TempPath = Join-Path -Path $env:TEMP -ChildPath $ArchiveFileName
    ## e.g. "C:\Users\...\AppData\Local\Temp\2026.07.16-11.16.30_GHEC-US-Repo.zip"
$ExcludedDirs = @($ArchiveFolderPath)
    ## never back up the backups themselves

Write-Host ''
Write-Host "Timestamp         = $Timestamp"
Write-Host "NetworkDrivePath  = $NetworkDrivePath"
Write-Host "ProjectTypeName   = $ProjectTypeName"
Write-Host "ProjectPath       = $ProjectPath"
Write-Host "ProjectName       = $ProjectName"
Write-Host "ArchiveFolderPath = $ArchiveFolderPath"
Write-Host "ArchiveFullPath   = $ArchiveFullPath"
Write-Host "TempPath          = $TempPath"
Write-Host "Excluded          = $($ExcludedDirs -join '; ')"
if ($DelaySeconds -gt 0) {
    Write-Host "Starting in $DelaySeconds second(s) - press Ctrl+C to cancel..." -ForegroundColor Yellow
    Start-Sleep -Seconds $DelaySeconds
}

#################################################################################
Write-Host ''
Write-Host 'Collecting files...' -ForegroundColor Cyan
$excludedPrefixes = $ExcludedDirs | ForEach-Object { $_.TrimEnd('\') + '\' }
$included = New-Object System.Collections.Generic.List[System.IO.FileInfo]
$excludedCount = 0
$excludedBytes = [int64]0
foreach ($file in Get-ChildItem -LiteralPath $ProjectPath -Recurse -File -Force -ErrorAction SilentlyContinue -ErrorVariable enumErrors) {
    $isExcluded = $false
    foreach ($prefix in $excludedPrefixes) {
        if ($file.FullName.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { $isExcluded = $true; break }
    }
    if ($isExcluded) { $excludedCount++; $excludedBytes += $file.Length }
    else { $included.Add($file) }
}
$includedBytes = [int64]($included | Measure-Object -Property Length -Sum).Sum
Write-Host ("Included : {0:N0} files, {1:N1} MB" -f $included.Count, ($includedBytes / 1MB))
Write-Host ("Excluded : {0:N0} files, {1:N1} MB (archive\backup)" -f $excludedCount, ($excludedBytes / 1MB))
if ($enumErrors.Count -gt 0) {
    Write-Host ("Warning  : {0} item(s) could not be enumerated and are not in the backup:" -f $enumErrors.Count) -ForegroundColor Yellow
    $enumErrors | Select-Object -First 10 | ForEach-Object { Write-Host "           $($_.Exception.Message)" -ForegroundColor Yellow }
}

if ($DryRun) {
    Write-Host ''
    Write-Host 'DRY RUN - nothing was written.' -ForegroundColor Magenta
    exit 0
}

#################################################################################
$scriptSuccess = $false
$skipped = New-Object System.Collections.Generic.List[string]
Write-Host ''
Write-Host "Compressing to temporary archive: $TempPath" -ForegroundColor Cyan
try {
    $zipStream = [System.IO.File]::Open($TempPath, [System.IO.FileMode]::CreateNew)
    $zip = New-Object System.IO.Compression.ZipArchive($zipStream, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        $index = 0
        foreach ($file in $included) {
            $index++
            if ($index % 250 -eq 0) {
                Write-Progress -Activity 'Backing up project' -Status "$index of $($included.Count)" -PercentComplete ([int](100 * $index / $included.Count))
            }
            $entryName = $file.FullName.Substring($ProjectPath.TrimEnd('\').Length + 1) -replace '\\', '/'
            try {
                # Open the source first so an unreadable file never leaves an empty entry behind.
                $source = [System.IO.File]::Open($file.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                try {
                    $entry = $zip.CreateEntry($entryName, [System.IO.Compression.CompressionLevel]::Fastest)
                    if ($file.LastWriteTime.Year -ge 1980) { $entry.LastWriteTime = $file.LastWriteTime }
                    $target = $entry.Open()
                    try { $source.CopyTo($target) } finally { $target.Dispose() }
                }
                finally { $source.Dispose() }
            }
            catch {
                $skipped.Add("$entryName  --  $($_.Exception.Message)")
            }
        }
    }
    finally {
        $zip.Dispose()
        $zipStream.Dispose()
        Write-Progress -Activity 'Backing up project' -Completed
    }
}
catch {
    Write-Host "Compression FAILED: $($_.Exception.Message)" -ForegroundColor Red
}

#################################################################################
if (-not (Test-Path -LiteralPath $TempPath -PathType Leaf)) {
    Write-Host 'No temporary .zip archive artifact was created.' -ForegroundColor Red
}
elseif (-not (Test-ZipIntegrity -Path $TempPath)) {
    Write-Host 'Integrity checks/tests on the temporary archive FAILED - the .zip has corruptions.' -ForegroundColor Red
    Write-Host "          Temporary artifact: $TempPath" -ForegroundColor Red
    Write-Host "          Intended source   : $ProjectPath" -ForegroundColor Red
}
else {
    Write-Host 'Integrity checks/tests on the temporary archive PASSED. Moving to the permanent location...' -ForegroundColor Green
    try {
        New-Item -ItemType Directory -Force -Path $ArchiveFolderPath | Out-Null
        Move-Item -LiteralPath $TempPath -Destination $ArchiveFullPath -Force
        if (Test-ZipIntegrity -Path $ArchiveFullPath) {
            Write-Host 'The archive was moved to the permanent directory and re-tested successfully!' -ForegroundColor Green
            $scriptSuccess = $true
        }
        else {
            Write-Host "Integrity re-test FAILED after the move: $ArchiveFullPath" -ForegroundColor Red
        }
    }
    catch {
        Write-Host "Moving the archive FAILED: $($_.Exception.Message)" -ForegroundColor Yellow
        Write-Host "          The tested temporary artifact remains at: $TempPath" -ForegroundColor Yellow
    }
}

#################################################################################
Write-Host ''
if ($skipped.Count -gt 0) {
    Write-Host ("    {0} file(s) could not be read and were skipped:" -f $skipped.Count) -ForegroundColor Yellow
    foreach ($item in $skipped) { Write-Host "        ! $item" -ForegroundColor Yellow }
    Write-Host ''
}
if ($scriptSuccess) {
    Write-Host '    SCRIPT EXECUTION RESULTS: SUCCESS' -ForegroundColor Green
    Write-Host '    -   Project archival directory path:' -ForegroundColor Green
    Write-Host "                $ArchiveFolderPath" -ForegroundColor Green
    Write-Host '    -   Project .zip artifact path:' -ForegroundColor Green
    Write-Host "                $ArchiveFullPath" -ForegroundColor Green
    Write-Host ("    -   Size: {0:N1} MB  |  Files: {1:N0}  |  Integrity check: PASSED" -f ((Get-Item -LiteralPath $ArchiveFullPath).Length / 1MB), ($included.Count - $skipped.Count)) -ForegroundColor Green
    Write-Host "    Run manually to re-verify:  7z t `"$ArchiveFullPath`"" -ForegroundColor Cyan
    exit 0
}
Write-Host '    SCRIPT EXECUTION RESULTS: FAILED' -ForegroundColor Red
Write-Host '    -   Review the output above for details.' -ForegroundColor Red
Write-Host '    -   Expected archive path (if partially created):' -ForegroundColor Yellow
Write-Host "                $ArchiveFullPath" -ForegroundColor Yellow
exit 1

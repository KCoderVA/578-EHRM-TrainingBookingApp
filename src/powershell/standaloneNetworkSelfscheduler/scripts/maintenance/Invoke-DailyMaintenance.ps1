# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: the once-a-day job. Backs up the live data (on the share AND off it), trims old files, then
  runs the health check.
.DESCRIPTION
  1. Copies data\registrations.ndjson, data\schedule.json, the seat snapshot, config and publish.json to
     <share>\data\archive\daily\<yyyy-MM-dd_HHmm>\ and checks the ledger copy reads back with the same row count.
  2. Copies that backup off the share to -LocalBackupDir (default: the git-ignored local\backups\ folder of this
     repo). Every employee can delete files on the share, so the off-share copy is the real safety net.
  3. Deletes daily backups and publish archives older than -RetentionDays (always keeps the newest 3 of each),
     and for option A/C processed request files and status files older than their retention.
  4. Deletes share log files older than -LogRetentionDays.
  5. Runs Get-SchedulerHealth.ps1 (with -Fix when -Fix is given) and exits with its code (0 OK, 1 Warn, 2 Fail).
  Schedule it with Task Scheduler on the developer PC, for example:
    schtasks /Create /SC DAILY /ST 05:30 /TN "EHRM Scheduler maintenance" /TR "powershell.exe -NoProfile -ExecutionPolicy Bypass -File <repo>\scripts\maintenance\Invoke-DailyMaintenance.ps1 -Fix"
.EXAMPLE
  .\Invoke-DailyMaintenance.ps1 -ShareRoot '\\server\share\Informatics\EHRMScheduler_B' -WhatIf
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible. Backups contain names and e-mail addresses: keep them in
  git-ignored or access-controlled folders only.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ShareRoot,
    [string]$LocalBackupDir,
    [switch]$NoLocalBackup,
    [int]$RetentionDays = 30,
    [int]$ProcessedRetentionDays = 14,
    [int]$StatusRetentionDays = 7,
    [int]$LogRetentionDays = 90,
    [switch]$Fix
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../common/DevCommon.ps1')
$ShareRoot = Resolve-DevShareRoot -ShareRoot $ShareRoot -MustExist
$variant = Resolve-DevVariant -ShareRoot $ShareRoot
. (Join-Path (Get-VariantSourceRoot -Variant $variant) 'lib/SchedulerCommon.ps1')
$cfg = Get-SchedulerConfig -ShareRoot $ShareRoot
$p = $cfg.Paths
$summary = New-Object System.Collections.ArrayList

# 1. backup on the share
$stamp = (Get-Date).ToString('yyyy-MM-dd_HHmm')
$dailyRoot = Join-Path $p.Archive 'daily'
$dest = Join-Path $dailyRoot $stamp
$items = @($p.Ledger, $p.Schedule, $p.Snapshot, (Join-Path $ShareRoot 'config/schedulerConfig.json'), (Join-Path $ShareRoot 'publish.json')) | Where-Object { Test-Path -LiteralPath $_ }
if ($PSCmdlet.ShouldProcess($dest, "back up $(@($items).Count) file(s)")) {
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    foreach ($i in $items) { Copy-Item -LiteralPath $i -Destination $dest -Force }
    if (Test-Path -LiteralPath $p.Ledger) {
        $live = Read-Ledger -Path $p.Ledger; $liveRows = $live.Count
        $copy = Read-Ledger -Path (Join-Path $dest 'registrations.ndjson'); $copyRows = $copy.Count
        # Registrations can arrive between the copy and the recount, so the copy may be behind but never ahead.
        if ($copyRows -gt $liveRows -or $copyRows -lt ($liveRows - 50)) { throw "Ledger backup check failed: copy has $copyRows rows, live has $liveRows." }
        [void]$summary.Add("backup $stamp ($copyRows ledger rows)")
    } else { [void]$summary.Add("backup $stamp (no ledger yet)") }

    # 2. off-share copy
    if (-not $NoLocalBackup) {
        if (-not $LocalBackupDir) { $LocalBackupDir = Join-Path (Get-DevRepoRoot) 'local/backups' }
        $leaf = '{0}_{1}' -f ($ShareRoot -replace '[\\/:]+', '_').Trim('_'), $stamp
        $local = Join-Path $LocalBackupDir $leaf
        New-Item -ItemType Directory -Path $local -Force | Out-Null
        Copy-Item -Path (Join-Path $dest '*') -Destination $local -Force
        [void]$summary.Add("off-share copy $local")
    }
}

# 3./4. retention
function Remove-OldItems {
    param([string]$Dir, [string]$Filter, [int]$Days, [int]$KeepNewest = 0, [switch]$Directories, [string]$What)
    if (-not (Test-Path -LiteralPath $Dir)) { return }
    $cut = (Get-Date).AddDays(-$Days)
    if ($Directories) { $all = @(Get-ChildItem -LiteralPath $Dir -Directory -Filter $Filter -ErrorAction SilentlyContinue) }
    else { $all = @(Get-ChildItem -LiteralPath $Dir -File -Filter $Filter -ErrorAction SilentlyContinue) }
    $keep = @{}; foreach ($k in @($all | Sort-Object LastWriteTime -Descending | Select-Object -First $KeepNewest)) { $keep[$k.FullName] = $true }
    $old = @($all | Where-Object { $_.LastWriteTime -lt $cut -and -not $keep.ContainsKey($_.FullName) })
    $n = 0
    foreach ($o in $old) {
        if ($PSCmdlet.ShouldProcess($o.FullName, "delete ($What older than $Days days)")) { Remove-Item -LiteralPath $o.FullName -Recurse -Force; $n++ }
    }
    if ($n) { [void]$summary.Add("deleted $n $What") }
}
Remove-OldItems -Dir $dailyRoot -Filter '*' -Days $RetentionDays -KeepNewest 3 -Directories -What 'daily backup(s)'
Remove-OldItems -Dir $p.Archive -Filter 'publish_*' -Days $RetentionDays -KeepNewest 3 -Directories -What 'publish archive(s)'
if ($cfg.Variant -eq 'optionAC_inboxIngest') {
    Remove-OldItems -Dir $p.Processed -Filter '*' -Days $ProcessedRetentionDays -Directories -What 'processed day folder(s)'
    Remove-OldItems -Dir $p.Status -Filter '*.json' -Days $StatusRetentionDays -What 'status file(s)'
}
Remove-OldItems -Dir $p.Logs -Filter '*.log' -Days $LogRetentionDays -What 'log file(s)'

if (-not $WhatIfPreference) { Write-SchedulerLog -Dir $p.Logs -Component 'maintenance' -Message ($summary -join '; ') }
Write-Host ("Maintenance: " + ($summary -join '; '))

# 5. health
$healthArgs = @{ ShareRoot = $ShareRoot }
if ($Fix -and -not $WhatIfPreference) { $healthArgs.Fix = $true }
& (Join-Path $PSScriptRoot 'Get-SchedulerHealth.ps1') @healthArgs
exit $LASTEXITCODE

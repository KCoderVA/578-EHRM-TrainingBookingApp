# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: collects the pilot users' readiness reports (<share>\logs\readiness\*.json, written by
  Test-WorkstationReadiness.ps1 -Report) into one table, and optionally a CSV.
.EXAMPLE
  .\Get-ReadinessSummary.ps1 -ShareRoot '\\server\share\Informatics\EHRMScheduler_B' -CsvPath ..\..\local\readiness.csv
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible. Read-only on the share.
#>
[CmdletBinding()]
param([string]$ShareRoot, [string]$CsvPath)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../common/DevCommon.ps1')
$ShareRoot = Resolve-DevShareRoot -ShareRoot $ShareRoot -MustExist
$dir = Join-Path $ShareRoot 'logs/readiness'
$files = @(Get-ChildItem -LiteralPath $dir -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)
if ($files.Count -eq 0) { Write-Host "No readiness reports in $dir yet."; return }

$rows = foreach ($f in $files) {
    try { $r = Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json } catch { Write-Warning "Unreadable: $($f.Name)"; continue }
    $by = @{}; foreach ($c in @($r.checks)) { $by[[string]$c.Check] = $c }
    $get = { param($n) if ($by.ContainsKey($n)) { '{0}: {1}' -f $by[$n].Status, $by[$n].Detail } else { '' } }
    [pscustomobject][ordered]@{
        CheckedUtc = $r.checkedUtc; Machine = $r.machine; User = $r.userName; OS = $r.os; Verdict = $r.verdict
        Language = & $get 'language'; Policy = & $get 'policy'; Location = & $get 'location'; Listener = & $get 'listener'
        Share = & $get 'share'; Directory = & $get 'directory'; Browser = & $get 'browser'
    }
}
$rows = @($rows)
$rows | Group-Object Verdict | ForEach-Object { Write-Host ('{0}: {1} PC(s)' -f $_.Name, $_.Count) }
$rows | Select-Object CheckedUtc, Machine, Verdict, Language, Listener | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Host
if ($CsvPath) { $rows | Export-DevCsv -Path $CsvPath; Write-Host "Wrote $CsvPath" }

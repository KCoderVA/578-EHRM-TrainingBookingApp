# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: creates the folder layout for one variant on the target share and proves this account can
  create, lock and delete files there (the same operations every user's watcher performs).
.DESCRIPTION
  Safe to re-run: existing folders and files are left alone. It never changes permissions. Next steps after it:
    1. scripts\deploy\Publish-ToShare.ps1            (copies the code)
    2. scripts\data\New-ScheduleFromPage.ps1 -ShareRoot <share> -Republish   (writes data\schedule.json and seats)
    3. scripts\deploy\New-StaffShortcut.ps1           (the shortcut staff double-click)
.EXAMPLE
  .\Initialize-ShareLayout.ps1 -ShareRoot '\\server\share\Informatics\EHRMScheduler_B' -Variant optionB_softLock
.EXAMPLE
  .\Initialize-ShareLayout.ps1 -WhatIf      # share root and variant from config\devSettings.local.json
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible. Use one share folder per variant for the side-by-side test.
#>
[CmdletBinding(SupportsShouldProcess)]
param([string]$ShareRoot, [ValidateSet('optionB_softLock', 'optionAC_inboxIngest')][string]$Variant)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../common/DevCommon.ps1')
$ShareRoot = Resolve-DevShareRoot -ShareRoot $ShareRoot
$Variant = Resolve-DevVariant -Variant $Variant -ShareRoot $ShareRoot
. (Join-Path (Get-VariantSourceRoot -Variant $Variant) 'lib/SchedulerCommon.ps1')

$existing = $null
if (Test-Path -LiteralPath $ShareRoot) { $existing = Get-ShareVariant -ShareRoot $ShareRoot }
if ($existing -and $existing -ne $Variant) {
    throw "This share already runs '$existing'. Use a separate folder for '$Variant' (the two variants must never share data)."
}

$folders = @('launcher', 'watcher', 'admin', 'lib', 'web', 'config', 'data', 'data/snapshots', 'data/locks', 'data/archive', 'logs')
if ($Variant -eq 'optionB_softLock') { $folders += 'data/locks/queue' }
else { $folders += 'ingest', 'data/inbox', 'data/processed', 'data/status' }

$created = 0
foreach ($f in $folders) {
    $full = Join-Path $ShareRoot $f
    if (-not (Test-Path -LiteralPath $full)) {
        if ($PSCmdlet.ShouldProcess($full, 'create folder')) { New-Item -ItemType Directory -Path $full -Force | Out-Null; $created++ }
    }
}
Write-Host ("Layout for {0} at {1}: {2} folder(s) created, {3} already there." -f $Variant, $ShareRoot, $created, ($folders.Count - $created))

if (-not $WhatIfPreference) {
    # The same file operations a watcher uses: exclusive create (the lock), append, atomic replace, delete.
    $locks = Join-Path $ShareRoot 'data/locks'
    $probe = Join-Path $locks ('.init_' + [guid]::NewGuid().ToString('N'))
    $h = Enter-FileLock -LockPath ($probe + '.lock') -TimeoutSeconds 5 -Owner 'initialize'
    if ($null -eq $h) { throw "Could not create a lock file in $locks." }
    $second = Enter-FileLock -LockPath ($probe + '.lock') -TimeoutSeconds 0 -Owner 'initialize-2'
    Exit-FileLock -Handle $h
    if ($null -ne $second) { Exit-FileLock -Handle $second; throw 'The share let two callers create the same lock file: exclusive create is not honored here. Do not use this location.' }
    Add-LedgerLines -Path ($probe + '.ndjson') -Lines @('{"probe":1}', '{"probe":2}')
    Write-JsonAtomic -Path ($probe + '.json') -Object ([pscustomobject]@{ probe = 1 })
    Write-JsonAtomic -Path ($probe + '.json') -Object ([pscustomobject]@{ probe = 2 })
    $back = Read-JsonFile -Path ($probe + '.json')
    Remove-Item -LiteralPath ($probe + '.ndjson'), ($probe + '.json') -Force
    if ($back.probe -ne 2) { throw 'Atomic replace did not work on this share.' }
    $offset = Get-ShareClockOffset -Dir $locks
    Write-Host ("Write test passed (exclusive create, append, atomic replace, delete). File-server clock offset: {0:N1} s." -f $offset.TotalSeconds)
}

@"

Permissions: every employee already has read + write on the facility share, and BOTH variants need it in data\
(users' watchers create and delete lock/ticket files, append to the ledger, and replace the seat snapshot).
Optional hardening to ask the share owner / IT for (it does not change how the scheduler works):
  - Code folders (launcher, watcher, admin, ingest, lib, web, config, tools): READ-only for staff, modify for the
    scheduler operators. Staff never write there, and this stops anyone editing the code every PC runs.
  - Keep data\ and logs\ read + write for staff (required). The daily maintenance script copies the ledger off the
    share, and the health check flags edited code (publish.json), so accidental deletes or edits can be recovered.
Next: .\Publish-ToShare.ps1 -ShareRoot '$ShareRoot' -Variant $Variant
"@ | Write-Host

# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  What the staff shortcut runs: starts this user's local watcher on a free loopback port, then opens the page.
.NOTES
  Version 0.1.0 (scaffold, untested on a VA workstation). Windows PowerShell 5.1 compatible.
  The share root is the folder above this launcher folder, so the whole tree can move (S:\ today, another path later).
#>
$ErrorActionPreference = 'Stop'
$shareRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

try {
    # A free loopback port and a one-time token for this session.
    $probe = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
    $probe.Start(); $port = ([Net.IPEndPoint]$probe.LocalEndpoint).Port; $probe.Stop()
    $token = [guid]::NewGuid().ToString('N')

    $watcher = Join-Path $shareRoot 'watcher/Start-SchedulerWatcher.ps1'
    $args = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$watcher`"",
              '-ShareRoot', "`"$shareRoot`"", '-Port', $port, '-Token', $token)
    $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $args -WindowStyle Hidden -PassThru

    $url = "http://127.0.0.1:$port/"
    $ready = $false
    for ($i = 0; $i -lt 40 -and -not $ready; $i++) {
        Start-Sleep -Milliseconds 250
        if ($proc.HasExited) { throw 'The local watcher stopped right after starting. See the logs folder on the share.' }
        try { $null = Invoke-WebRequest -Uri ($url + 'api/ping') -UseBasicParsing -TimeoutSec 2; $ready = $true } catch { }
    }
    if (-not $ready) { throw 'The local watcher did not answer in time.' }

    Start-Process ($url + '?t=' + $token)
} catch {
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show("The scheduler could not start.`n`n$($_.Exception.Message)`n`nPlease contact the Informatics team.", 'EHRM Training Scheduler')
    exit 1
}

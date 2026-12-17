# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  What the staff shortcut runs: starts (or reuses) this user's local watcher, then opens the page in the browser.
.NOTES
  Version 0.3.0 (untested on a VA workstation). Windows PowerShell 5.1 compatible. Identical in every variant.
  The share root is the folder above this launcher folder, so the whole tree can move without edits.
  If this user already has a watcher running for the same share (double-click twice), it is reused.
#>
param([switch]$NoBrowser)
$ErrorActionPreference = 'Stop'
$shareRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

function Test-Watcher([int]$Port) {
    # Returns the host name the watcher answers on (127.0.0.1, or localhost when Windows refused 127.0.0.1), or
    # $null. No proxy: a facility proxy or PAC file must never see, or slow down, a loopback request.
    foreach ($h in @('127.0.0.1', 'localhost')) {
        try {
            $r = [Net.WebRequest]::Create("http://${h}:$Port/api/ping")
            $r.Proxy = $null; $r.Timeout = 2000
            $resp = $r.GetResponse(); $resp.Close()
            return $h
        } catch { }
    }
    return $null
}

try {
    $stateDir = $env:LOCALAPPDATA
    if ([string]::IsNullOrEmpty($stateDir)) { $stateDir = [IO.Path]::GetTempPath() }
    $stateDir = Join-Path $stateDir 'EHRMScheduler'
    $stateFile = Join-Path $stateDir 'watcher.json'

    # Reuse a running watcher for this user and share.
    if (Test-Path -LiteralPath $stateFile) {
        try {
            $prev = Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json
            $alive = $null -ne (Get-Process -Id ([int]$prev.pid) -ErrorAction SilentlyContinue)
            if ($alive -and $prev.shareRoot -eq $shareRoot) {
                $h = Test-Watcher ([int]$prev.port)
                if ($h) {
                    if (-not $NoBrowser) { Start-Process ('http://{0}:{1}/?t={2}' -f $h, $prev.port, $prev.token) }
                    return
                }
            }
        } catch { }
    }

    # A free loopback port and a one-time token for this session.
    $probe = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
    $probe.Start(); $port = ([Net.IPEndPoint]$probe.LocalEndpoint).Port; $probe.Stop()
    $token = [guid]::NewGuid().ToString('N')

    $watcher = Join-Path $shareRoot 'watcher/Start-SchedulerWatcher.ps1'
    $exe = 'powershell.exe'
    if (-not (Get-Command $exe -ErrorAction SilentlyContinue)) { $exe = 'pwsh' }
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$watcher`"",
                 '-ShareRoot', "`"$shareRoot`"", '-Port', $port, '-Token', $token)
    $proc = Start-Process -FilePath $exe -ArgumentList $argList -WindowStyle Hidden -PassThru

    $hostName = $null
    for ($i = 0; $i -lt 60 -and -not $hostName; $i++) {
        Start-Sleep -Milliseconds 250
        if ($proc.HasExited) { throw 'The local watcher stopped right after starting. See the logs folder on the share.' }
        $hostName = Test-Watcher $port
    }
    if (-not $hostName) { throw 'The local watcher did not answer in time.' }

    if (-not (Test-Path -LiteralPath $stateDir)) { New-Item -ItemType Directory -Path $stateDir -Force | Out-Null }
    ConvertTo-Json -InputObject ([pscustomobject]@{ pid = $proc.Id; host = $hostName; port = $port; token = $token; shareRoot = $shareRoot; started = (Get-Date).ToString('o') }) |
        Set-Content -LiteralPath $stateFile -Encoding UTF8

    if (-not $NoBrowser) { Start-Process ('http://{0}:{1}/?t={2}' -f $hostName, $port, $token) }
} catch {
    $msg = "The scheduler could not start.`n`n$($_.Exception.Message)`n`nPlease contact the Informatics team."
    try {
        Add-Type -AssemblyName System.Windows.Forms
        [void][System.Windows.Forms.MessageBox]::Show($msg, 'EHRM Training Scheduler')
    } catch { Write-Error $msg }
    exit 1
}

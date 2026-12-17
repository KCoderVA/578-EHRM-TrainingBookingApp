# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Pilot / developer tool: checks whether THIS computer and account can run the network-drive scheduler, and
  answers the open questions that can only be answered on a real VA workstation.
.DESCRIPTION
  Self-contained (does not load the scheduler library) and safe: it only creates and deletes its own probe files
  and opens a loopback port for a moment. Checks:
    powershell    version and edition
    language      FullLanguage is required (Constrained Language Mode, set by AppLocker/WDAC, blocks the watcher)
    policy        execution policies, and whether "-ExecutionPolicy Bypass" really takes effect in a new process
    location      whether this script itself ran from a network path (proves share scripts are allowed to run)
    listener      a loopback web server on 127.0.0.1 and/or localhost, as the watcher needs (no admin rights)
    share         exclusive file create, append, replace and delete in <share>\data\locks; file-server clock offset
    directory     the Active Directory lookup that pre-fills the user's e-mail (result is not recorded)
    browser       the default browser and proxy settings (information only)
  -Report writes the result (no e-mail or display name) to <share>\logs\readiness\ for the developer to collect
  with scripts\testing\Get-ReadinessSummary.ps1. Published to the share as tools\ by Publish-ToShare.ps1
  -IncludeReadinessTool, with Check-My-Computer.bat for pilot users to double-click.
.EXAMPLE
  .\Test-WorkstationReadiness.ps1 -ShareRoot '\\server\share\Informatics\EHRMScheduler_B' -Report
.NOTES
  Version 0.3.0. Windows PowerShell 5.1 compatible. Written so it still reports (instead of crashing) when the
  session is in Constrained Language Mode.
#>
[CmdletBinding()]
param([string]$ShareRoot, [switch]$Report)

$ErrorActionPreference = 'Continue'
$checks = New-Object System.Collections.ArrayList
function Add-Check([string]$Name, [string]$Status, [string]$Detail) {
    [void]$checks.Add([pscustomobject][ordered]@{ Check = $Name; Status = $Status; Detail = $Detail })
}
$full = $ExecutionContext.SessionState.LanguageMode -eq 'FullLanguage'
$machine = $env:COMPUTERNAME; if (-not $machine) { $machine = 'unknown-pc'; try { $machine = [Environment]::MachineName } catch { } }
$account = $env:USERNAME; if (-not $account) { $account = 'unknown-user'; if ($env:USER) { $account = $env:USER } }

# powershell
$psv = $PSVersionTable.PSVersion
$st = 'Pass'; if ($psv.Major -lt 5 -or ($psv.Major -eq 5 -and $psv.Minor -lt 1)) { $st = 'Fail' }
Add-Check 'powershell' $st ("{0} {1} ({2})" -f $psv, $PSVersionTable.PSEdition, $Host.Name)

# language
$lm = [string]$ExecutionContext.SessionState.LanguageMode
if ($full) { Add-Check 'language' 'Pass' 'FullLanguage' }
else { Add-Check 'language' 'Fail' "$lm - the watcher cannot run. Ask OIT whether scripts from this share (or signed by the developer) can be allowed by the AppLocker/WDAC policy." }

# policy
$pol = @(Get-ExecutionPolicy -List | ForEach-Object { '{0}={1}' -f $_.Scope, $_.ExecutionPolicy }) -join ', '
$gpo = @(Get-ExecutionPolicy -List | Where-Object { $_.Scope -in 'MachinePolicy', 'UserPolicy' -and [string]$_.ExecutionPolicy -ne 'Undefined' })
$effective = ''
try {
    $exe = 'powershell.exe'
    if ($env:SystemRoot) {
        $candidate = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        if (Test-Path -LiteralPath $candidate) { $exe = $candidate }
    }
    $effective = (& $exe -NoProfile -ExecutionPolicy Bypass -Command '[string](Get-ExecutionPolicy) + "|" + [string]$ExecutionContext.SessionState.LanguageMode' 2>$null | Select-Object -Last 1)
} catch { $effective = 'could not start powershell.exe: ' + $_.Exception.Message }
$st = 'Pass'
if ($effective -notmatch '^(Bypass|Unrestricted)\|') { $st = 'Warn' }
if ($effective -match '^(AllSigned|Restricted)\|') { $st = 'Fail' }
$detail = "New process with -ExecutionPolicy Bypass reports: $effective. Policies: $pol."
if ($gpo.Count) { $detail += ' Group Policy sets the policy, so -ExecutionPolicy Bypass may be ignored and scripts may need to be signed.' }
Add-Check 'policy' $st $detail

# location
$me = $PSCommandPath
if ([string]::IsNullOrEmpty($me)) { $me = $MyInvocation.MyCommand.Path }
$onNetwork = $false
if ($me -like '\\*') { $onNetwork = $true }
elseif ($me -match '^([A-Za-z]:)') {
    try { $onNetwork = [int](Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='$($Matches[1])'" -ErrorAction Stop).DriveType -eq 4 } catch { }
}
if ($onNetwork) { Add-Check 'location' 'Pass' "This script ran from the network ($me), so scripts on the share can run on this PC." }
else { Add-Check 'location' 'Info' "Ran from a local path ($me). Run it from the share (tools\Check-My-Computer.bat) to prove share scripts may run." }

# listener
if ($full) {
    $works = @()
    foreach ($h in @('127.0.0.1', 'localhost')) {
        $l = $null
        try {
            $probe = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
            $probe.Start(); $port = ([Net.IPEndPoint]$probe.LocalEndpoint).Port; $probe.Stop()
            $l = New-Object System.Net.HttpListener
            $l.Prefixes.Add("http://${h}:$port/")
            $l.Start()
            $pending = $l.BeginGetContext($null, $null)
            $req = [Net.WebRequest]::Create("http://${h}:$port/probe")
            $req.Proxy = $null; $req.Timeout = 5000
            $respAsync = $req.BeginGetResponse($null, $null)
            if (-not $pending.AsyncWaitHandle.WaitOne(5000)) { throw 'no request arrived' }
            $ctx = $l.EndGetContext($pending)
            $bytes = [Text.Encoding]::ASCII.GetBytes('ok')
            $ctx.Response.ContentLength64 = $bytes.Length
            $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length); $ctx.Response.OutputStream.Close()
            $resp = $req.EndGetResponse($respAsync); $resp.Close()
            $works += $h
        } catch { Add-Check "listener $h" 'Info' $_.Exception.Message }
        finally { if ($null -ne $l) { try { $l.Close() } catch { } } }
    }
    if ($works.Count) { Add-Check 'listener' 'Pass' ("Loopback web server works on: {0}." -f ($works -join ', ')) }
    else { Add-Check 'listener' 'Fail' 'Neither http://127.0.0.1 nor http://localhost could be served without admin rights.' }
} else { Add-Check 'listener' 'Skip' 'Needs FullLanguage.' }

# share
if ($ShareRoot) {
    $locks = Join-Path $ShareRoot 'data\locks'
    if (-not (Test-Path -LiteralPath $locks)) { Add-Check 'share' 'Fail' "Not found or no access: $locks" }
    elseif (-not $full) {
        try {
            $f = Join-Path $locks ('.ready_' + [guid]::NewGuid().ToString('N') + '.probe')
            Set-Content -LiteralPath $f -Value 'x'; Remove-Item -LiteralPath $f -Force
            Add-Check 'share' 'Pass' 'Can create and delete files (lock semantics not tested: needs FullLanguage).'
        } catch { Add-Check 'share' 'Fail' $_.Exception.Message }
    } else {
        $base = Join-Path $locks ('.ready_' + [guid]::NewGuid().ToString('N'))
        try {
            $before = [DateTime]::UtcNow
            $fs = [IO.File]::Open($base + '.lock', [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read -bor [IO.FileShare]::Delete)
            $fs.Dispose()
            $after = [DateTime]::UtcNow
            $second = $false
            try { $fs2 = [IO.File]::Open($base + '.lock', [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None); $fs2.Dispose(); $second = $true } catch { }
            $server = (Get-Item -LiteralPath ($base + '.lock') -Force).LastWriteTimeUtc
            $offset = ($server - $before.AddTicks([long](($after - $before).Ticks / 2))).TotalSeconds
            [IO.File]::AppendAllText($base + '.ndjson', "1`n"); [IO.File]::AppendAllText($base + '.ndjson', "2`n")
            [IO.File]::WriteAllText($base + '.tmp', 'new'); [IO.File]::WriteAllText($base + '.json', 'old')
            [IO.File]::Replace($base + '.tmp', $base + '.json', [NullString]::Value)
            $ok = ([IO.File]::ReadAllText($base + '.json') -eq 'new') -and (@([IO.File]::ReadAllLines($base + '.ndjson')).Count -eq 2)
            if ($second) { Add-Check 'share' 'Fail' 'Two exclusive creates of the same file both succeeded: this location cannot be used for locks.' }
            elseif (-not $ok) { Add-Check 'share' 'Fail' 'Append or atomic replace did not work.' }
            else {
                $st = 'Pass'; if ([Math]::Abs($offset) -gt 120) { $st = 'Warn' }
                Add-Check 'share' $st ("Exclusive create, append, replace and delete work. File-server clock differs from this PC by {0:N1} s." -f $offset)
            }
        } catch { Add-Check 'share' 'Fail' $_.Exception.Message }
        finally { foreach ($x in '.lock', '.ndjson', '.json', '.tmp') { Remove-Item -LiteralPath ($base + $x) -Force -ErrorAction SilentlyContinue } }
    }
} else { Add-Check 'share' 'Skip' 'No -ShareRoot given.' }

# directory
if ($full) {
    try {
        $hit = ([ADSISearcher]"(&(objectCategory=user)(samaccountname=$($env:USERNAME)))").FindOne()
        if ($null -ne $hit -and $hit.Properties['mail'].Count -gt 0) { Add-Check 'directory' 'Pass' 'Found this account''s e-mail address (the page will pre-fill it).' }
        else { Add-Check 'directory' 'Warn' 'No e-mail found in the directory: users would type their e-mail address.' }
    } catch { Add-Check 'directory' 'Warn' ('Directory lookup failed: ' + $_.Exception.Message) }
} else { Add-Check 'directory' 'Skip' 'Needs FullLanguage.' }

# browser
$prog = ''
try { $prog = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\http\UserChoice' -ErrorAction Stop).ProgId } catch { $prog = 'unknown' }
$proxy = ''
try {
    $is = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
    $parts = @()
    if ($is.PSObject.Properties['ProxyEnable'] -and $is.ProxyEnable -eq 1) { $parts += 'proxy on' } else { $parts += 'proxy off' }
    if ($is.PSObject.Properties['AutoConfigURL'] -and $is.AutoConfigURL) { $parts += 'PAC script' }
    if ($is.PSObject.Properties['ProxyOverride'] -and $is.ProxyOverride) { $parts += 'bypass list set' }
    $proxy = $parts -join ', '
} catch { $proxy = 'unknown' }
Add-Check 'browser' 'Info' "Default browser: $prog; $proxy (Edge and Chrome never send loopback addresses to a proxy)."

# verdict
$fails = @($checks | Where-Object { $_.Status -eq 'Fail' })
$warns = @($checks | Where-Object { $_.Status -eq 'Warn' })
$verdict = 'READY'
if ($fails.Count) { $verdict = 'NOT READY' } elseif ($warns.Count) { $verdict = 'READY WITH WARNINGS' }
$checks | Format-Table -AutoSize -Wrap | Out-String -Width 200 | Write-Host
Write-Host ("Result: {0}" -f $verdict)

if ($Report -and $ShareRoot) {
    try {
        $dir = Join-Path $ShareRoot 'logs\readiness'
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $os = ''
        try { $os = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop | ForEach-Object { '{0} {1}' -f $_.Caption, $_.Version }) } catch { }
        $obj = [pscustomobject][ordered]@{
            schemaVersion = 1; checkedUtc = (Get-Date).ToUniversalTime().ToString('o'); machine = $machine; userName = $account
            os = $os; verdict = $verdict; checks = @($checks.ToArray())
        }
        $file = Join-Path $dir ('{0}_{1}_{2}.json' -f $machine, $account, (Get-Date).ToString('yyyyMMdd-HHmmss'))
        ConvertTo-Json -InputObject $obj -Depth 4 | Set-Content -LiteralPath $file -Encoding UTF8
        Write-Host "Saved for the scheduler team: $file"
    } catch { Write-Host ("Could not save the report: " + $_.Exception.Message) }
}

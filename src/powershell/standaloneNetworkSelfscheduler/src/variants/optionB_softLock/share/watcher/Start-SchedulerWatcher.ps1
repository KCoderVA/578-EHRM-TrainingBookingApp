# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  This user's local watcher: a tiny web server on this PC's loopback address that serves the page from the share
  and handles the page's requests. Identical in every variant; the write model lives in lib\VariantWriter.ps1.
.DESCRIPTION
  - Listens on http://127.0.0.1:<port>/, or http://localhost:<port>/ when Windows refuses 127.0.0.1 to a
    non-admin account (some builds only let standard users register "localhost" without a URL reservation).
    Requests from any other computer are refused, even if the firewall lets one through. No admin rights needed.
  - Page files (web\) are served without a token; every /api/* call needs the one-time token the launcher made,
    and POSTs must come from this watcher's own origin (blocks other web pages from posting).
  - Endpoints: /api/ping, /api/heartbeat, /api/bye, /api/context, /api/sessions, /api/status/<id>, /api/submit.
  - Exits after -IdleMinutes without page activity, or 20 seconds after the page closes.
.NOTES
  Version 0.3.0 (untested on a VA workstation). Windows PowerShell 5.1 compatible.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ShareRoot,
    [Parameter(Mandatory)][int]$Port,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{32}$')][string]$Token,
    [int]$IdleMinutes = 20,
    [int]$ByeGraceSeconds = 20
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/SchedulerCommon.ps1')
. (Join-Path $PSScriptRoot '../lib/VariantWriter.ps1')

$cfg = Get-SchedulerConfig -ShareRoot $ShareRoot
$paths = $cfg.Paths
$userContext = Get-CurrentUserContext
$ledgerCache = New-LedgerCache
$typedEmail = $null     # used only when the directory lookup found no e-mail for this user
$lastSeen = Get-Date
$byeAt = $null

$mime = @{ '.html' = 'text/html; charset=utf-8'; '.js' = 'application/javascript; charset=utf-8'; '.css' = 'text/css; charset=utf-8'
           '.json' = 'application/json; charset=utf-8'; '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.svg' = 'image/svg+xml'; '.ico' = 'image/x-icon' }

function Send-Bytes {
    param($Context, [int]$Code, [byte[]]$Bytes, [string]$ContentType)
    $res = $Context.Response
    $res.StatusCode = $Code
    $res.ContentType = $ContentType
    $res.Headers.Add('Cache-Control', 'no-store')
    $res.Headers.Add('X-Content-Type-Options', 'nosniff')
    $res.ContentLength64 = $Bytes.Length
    $res.OutputStream.Write($Bytes, 0, $Bytes.Length)
    $res.OutputStream.Close()
}
function Send-Json {
    param($Context, [int]$Code, $Object)
    $body = $Object
    if ($Object -isnot [string]) { $body = ConvertTo-Json -InputObject $Object -Depth 8 -Compress }
    Send-Bytes $Context $Code ([Text.Encoding]::UTF8.GetBytes([string]$body)) 'application/json; charset=utf-8'
}
function Read-Body {
    param($Request)
    if ($Request.ContentLength64 -gt 65536) { throw 'request too large' }
    $reader = New-Object IO.StreamReader($Request.InputStream, [Text.Encoding]::UTF8)
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function Get-SessionsJson {
    # The published snapshot as-is (no re-serializing). If none exists yet, it is computed read-only.
    if (Test-Path -LiteralPath $paths.Snapshot) {
        for ($i = 0; $i -lt 4; $i++) {
            try { return [IO.File]::ReadAllText($paths.Snapshot, [Text.Encoding]::UTF8) } catch { Start-Sleep -Milliseconds 75 }
        }
    }
    $sch = Get-Schedule -Config $cfg
    [void](Update-LedgerCache -Cache $ledgerCache -Path $paths.Ledger)
    $summary = Get-SeatSummary -Sessions $sch.Sessions -Tracker (Get-LedgerTracker -Cache $ledgerCache -Schedule $sch)
    return (ConvertTo-Json -InputObject ([pscustomobject]@{ schemaVersion = 2; generatedUtc = [DateTime]::UtcNow.ToString('o'); computed = $true; sessions = $summary }) -Depth 6 -Compress)
}

function Get-ContextObject {
    $regs = @()
    $email = $userContext.email
    if (-not $email) { $email = $typedEmail }
    if ($email) {
        try {
            $sch = Get-Schedule -Config $cfg
            [void](Update-LedgerCache -Cache $ledgerCache -Path $paths.Ledger)
            $regs = Get-UserRegistrations -Sessions $sch.Sessions -Email $email -Tracker (Get-LedgerTracker -Cache $ledgerCache -Schedule $sch)
        } catch { Write-SchedulerLog -Dir $paths.Logs -Component 'watcher' -Message "context: $($_.Exception.Message)" }
    }
    $page = $cfg.Settings.page
    $user = $userContext
    if (-not $userContext.email -and $typedEmail) { $user = $userContext.PSObject.Copy(); $user.email = $typedEmail }
    return [pscustomobject][ordered]@{
        user          = $user
        registrations = @($regs)
        variant       = $cfg.Variant
        version       = $script:SchedulerLibVersion
        settings      = [pscustomobject]@{ title = $page.title; supportContact = $page.supportContact; pollStatusSeconds = $page.pollStatusSeconds
                                           heartbeatSeconds = $page.heartbeatSeconds; allowRegisterOthers = [bool]$cfg.Settings.registration.allowRegisterOthers }
    }
}

function New-SubmissionFromPayload {
    param($Payload)
    $email = [string](Get-Prop $Payload 'email' '')
    $name = [string](Get-Prop $Payload 'name' '')
    # Unless the config allows registering other people, the directory identity wins over what was typed.
    if ($userContext.email -and -not [bool]$cfg.Settings.registration.allowRegisterOthers) {
        $email = $userContext.email
        if ($userContext.displayName) { $name = $userContext.displayName }
    }
    return [pscustomobject][ordered]@{
        submissionId = [guid]::NewGuid().ToString('N')
        submittedUtc = [DateTime]::UtcNow.ToString('o')
        action       = [string](Get-Prop $Payload 'action' 'Register')
        email        = $email.Trim()
        name         = $name.Trim()
        role         = [string](Get-Prop $Payload 'role' '')
        sessionKeys  = @(@(Get-Prop $Payload 'sessionKeys' @()) | ForEach-Object { [string]$_ } | Select-Object -Unique)
        userName     = $userContext.userName
        machine      = $userContext.machine
        schemaVersion = 2
    }
}

Invoke-SchedulerWarmup -Config $cfg -Cache $ledgerCache

$listener = $null; $bindError = ''
foreach ($hostName in @('127.0.0.1', 'localhost')) {
    $candidate = New-Object System.Net.HttpListener
    $candidate.Prefixes.Add("http://${hostName}:$Port/")
    try { $candidate.Start(); $listener = $candidate; break }
    catch { $bindError = $_.Exception.Message; try { $candidate.Close() } catch { } }
}
if ($null -eq $listener) { throw "Could not listen on port ${Port}: $bindError" }
$prefix = "http://${hostName}:$Port/"
$origin = "http://${hostName}:$Port"
Write-SchedulerLog -Dir $paths.Logs -Component 'watcher' -Message "started $prefix variant=$($cfg.Variant) user=$($userContext.userName)"

try {
    while ($listener.IsListening) {
        $async = $listener.BeginGetContext($null, $null)
        while (-not $async.AsyncWaitHandle.WaitOne(1000)) {
            if (((Get-Date) - $lastSeen).TotalMinutes -gt $IdleMinutes) { throw [OperationCanceledException]'idle timeout' }
            if ($null -ne $byeAt -and ((Get-Date) - $byeAt).TotalSeconds -gt $ByeGraceSeconds) { throw [OperationCanceledException]'page closed' }
        }
        $ctx = $listener.EndGetContext($async)
        try {
            $req = $ctx.Request
            if (-not [Net.IPAddress]::IsLoopback($req.RemoteEndPoint.Address)) { Send-Json $ctx 403 '{"error":"local requests only"}'; continue }
            $path = $req.Url.AbsolutePath

            if ($path -eq '/api/ping') { Send-Json $ctx 200 '{"ok":true}'; continue }

            if ($path.StartsWith('/api/')) {
                $supplied = $req.Headers['X-Scheduler-Token']
                if ([string]::IsNullOrEmpty($supplied)) { $supplied = $req.QueryString['t'] }
                if ($supplied -ne $Token) { Send-Json $ctx 403 '{"error":"bad token"}'; continue }
                $o = $req.Headers['Origin']
                if ($req.HttpMethod -eq 'POST' -and $o -and $o -ne $origin) { Send-Json $ctx 403 '{"error":"bad origin"}'; continue }
                $lastSeen = Get-Date
                if ($path -ne '/api/bye') { $byeAt = $null }
            }

            switch -Regex ($path) {
                '^/api/heartbeat$' { Send-Json $ctx 200 '{"ok":true}'; break }
                '^/api/bye$' { $byeAt = Get-Date; Send-Json $ctx 200 '{"ok":true}'; break }
                '^/api/context$' { Send-Json $ctx 200 (Get-ContextObject); break }
                '^/api/sessions$' {
                    try { Send-Json $ctx 200 (Get-SessionsJson) } catch { Send-Json $ctx 503 (@{ error = 'no schedule published yet' }) }
                    break
                }
                '^/api/status/([0-9a-f]{32})$' { Send-Json $ctx 200 (Get-VariantStatus -Config $cfg -SubmissionId $Matches[1] -Cache $ledgerCache); break }
                '^/api/submit$' {
                    if ($req.HttpMethod -ne 'POST') { Send-Json $ctx 405 '{"error":"POST only"}'; break }
                    $payload = $null
                    try { $payload = ConvertFrom-Json -InputObject (Read-Body $req) } catch { Send-Json $ctx 400 (@{ error = 'body is not valid JSON' }); break }
                    $sub = New-SubmissionFromPayload $payload
                    $problems = Test-SubmissionShape -Submission $sub -MaxSessions ([int]$cfg.Settings.registration.maxSessionsPerSubmission)
                    if ($problems.Count -gt 0) { Send-Json $ctx 400 (@{ error = ($problems -join '; ') }); break }
                    $r = Invoke-VariantSubmit -Config $cfg -Submission $sub -Cache $ledgerCache
                    if (-not $userContext.email -and $r.Code -in 200, 202) { $typedEmail = $sub.email }
                    Write-SchedulerLog -Dir $paths.Logs -Component 'watcher' -Message ("{0} {1} {2} keys -> {3}" -f $sub.action, $sub.submissionId, @($sub.sessionKeys).Count, $r.Code)
                    Send-Json $ctx $r.Code $r.Body
                    break
                }
                '^/api/' { Send-Json $ctx 404 '{"error":"unknown endpoint"}'; break }
                default {
                    if ($req.HttpMethod -ne 'GET') { Send-Json $ctx 405 '{"error":"GET only"}'; break }
                    $rel = [Uri]::UnescapeDataString($path.TrimStart('/'))
                    if ($rel -eq '') { $rel = 'index.html' }
                    $webRoot = [IO.Path]::GetFullPath($paths.Web).TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
                    $full = [IO.Path]::GetFullPath((Join-Path $paths.Web $rel))
                    $ext = [IO.Path]::GetExtension($full).ToLower()
                    if (-not $full.StartsWith($webRoot, [StringComparison]::OrdinalIgnoreCase)) { Send-Json $ctx 403 '{"error":"forbidden"}' }
                    elseif (-not $mime.ContainsKey($ext)) { Send-Json $ctx 404 '{"error":"not found"}' }
                    elseif (Test-Path -LiteralPath $full -PathType Leaf) { Send-Bytes $ctx 200 ([IO.File]::ReadAllBytes($full)) $mime[$ext] }
                    else { Send-Json $ctx 404 '{"error":"not found"}' }
                }
            }
        } catch [OperationCanceledException] { throw }
        catch {
            Write-SchedulerLog -Dir $paths.Logs -Component 'watcher' -Message "request error on $($ctx.Request.Url.AbsolutePath): $($_.Exception.Message)"
            try { Send-Json $ctx 500 '{"error":"watcher error"}' } catch { }
        }
    }
} catch [OperationCanceledException] {
    Write-SchedulerLog -Dir $paths.Logs -Component 'watcher' -Message "exiting: $($_.Exception.Message)"
} finally {
    $listener.Stop(); $listener.Close()
}

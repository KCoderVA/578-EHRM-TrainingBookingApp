# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Per-user local watcher: serves the scheduler page on http://127.0.0.1:<port>/ and turns the user's submit click
  into ONE new file in the share's inbox folder.
.DESCRIPTION
  - Listens on the loopback address only (no firewall change, no admin rights; nothing off the machine can connect).
  - Every request except /api/ping must carry the one-time token the launcher generated (blocks other local web
    pages from posting to the watcher).
  - Never edits a shared file. A submission is written as <utc>_<guid>.json (temp name, then rename) in data\inbox;
    the ingest job (one writer) decides seats later. This works with "create files, but not change or delete" rights.
  - Exits by itself when the page stops sending heartbeats.
.NOTES
  Version 0.1.0 (scaffold, untested on a VA workstation). Windows PowerShell 5.1 compatible.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ShareRoot,
    [Parameter(Mandatory)][int]$Port,
    [Parameter(Mandatory)][string]$Token,
    [int]$IdleMinutes = 20
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../lib/SchedulerCommon.ps1')

$cfg = Get-SchedulerConfig -ShareRoot $ShareRoot
$paths = $cfg.Paths
$userContext = Get-CurrentUserContext
$lastBeat = Get-Date
$prefix = "http://127.0.0.1:$Port/"

$mime = @{ '.html' = 'text/html; charset=utf-8'; '.js' = 'application/javascript'; '.css' = 'text/css'; '.json' = 'application/json'
           '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.svg' = 'image/svg+xml'; '.ico' = 'image/x-icon' }

function Send-Response {
    param($Context, [int]$Code, [string]$Body, [string]$ContentType = 'application/json; charset=utf-8')
    $bytes = [Text.Encoding]::UTF8.GetBytes($Body)
    $Context.Response.StatusCode = $Code
    $Context.Response.ContentType = $ContentType
    $Context.Response.Headers.Add('Cache-Control', 'no-store')
    $Context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $Context.Response.OutputStream.Close()
}

function Send-File {
    param($Context, [string]$FullPath)
    $ext = [IO.Path]::GetExtension($FullPath).ToLower()
    $type = 'application/octet-stream'
    if ($mime.ContainsKey($ext)) { $type = $mime[$ext] }
    $bytes = [IO.File]::ReadAllBytes($FullPath)
    $Context.Response.StatusCode = 200
    $Context.Response.ContentType = $type
    $Context.Response.Headers.Add('Cache-Control', 'no-store')
    $Context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    $Context.Response.OutputStream.Close()
}

function Get-MyRegistrations {
    # Reads the published per-user file, never the ledger itself.
    param([string]$Email)
    if ([string]::IsNullOrWhiteSpace($Email)) { return @() }
    $safe = ($Email.ToLower() -replace '[^a-z0-9@._-]', '_')
    $p = Join-Path $paths.Root ("data/users/{0}.json" -f $safe)
    $d = Read-JsonFile -Path $p -Default @()
    return @($d)
}

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($prefix)
$listener.Start()
Write-SchedulerLog -Dir $paths.Logs -Component 'watcher' -Message "started $prefix for $($userContext.userName)"

try {
    while ($listener.IsListening) {
        $async = $listener.BeginGetContext($null, $null)
        while (-not $async.AsyncWaitHandle.WaitOne(1000)) {
            if (((Get-Date) - $lastBeat).TotalMinutes -gt $IdleMinutes) { throw [OperationCanceledException]'idle timeout' }
        }
        $ctx = $listener.EndGetContext($async)
        try {
            $req = $ctx.Request
            $path = $req.Url.AbsolutePath

            if ($path -eq '/api/ping') { Send-Response $ctx 200 '{"ok":true}'; continue }

            $supplied = $req.Headers['X-Scheduler-Token']
            if ([string]::IsNullOrEmpty($supplied)) { $supplied = $req.QueryString['t'] }
            if ($supplied -ne $Token) { Send-Response $ctx 403 '{"error":"bad token"}'; continue }

            # Origin must be this watcher itself.
            $origin = $req.Headers['Origin']
            if ($origin -and $origin -ne "http://127.0.0.1:$Port") { Send-Response $ctx 403 '{"error":"bad origin"}'; continue }

            switch -Regex ($path) {
                '^/api/heartbeat$' { $lastBeat = Get-Date; Send-Response $ctx 200 '{"ok":true}'; break }
                '^/api/context$' {
                    $body = [pscustomobject]@{ user = $userContext; registrations = (Get-MyRegistrations -Email $userContext.email); settings = $cfg.Settings.page }
                    Send-Response $ctx 200 ($body | ConvertTo-Json -Depth 6); break
                }
                '^/api/sessions$' {
                    $snap = Read-JsonFile -Path $paths.Snapshot
                    if ($null -eq $snap) { Send-Response $ctx 503 '{"error":"no snapshot published yet"}' }
                    else { Send-Response $ctx 200 ($snap | ConvertTo-Json -Depth 8) }
                    break
                }
                '^/api/status/([0-9a-f]{32})$' {
                    $f = Join-Path $paths.Status ($Matches[1] + '.json')
                    if (Test-Path -LiteralPath $f) { Send-Response $ctx 200 (Get-Content -LiteralPath $f -Raw -Encoding UTF8) }
                    else { Send-Response $ctx 200 '{"state":"Pending"}' }
                    break
                }
                '^/api/submit$' {
                    if ($req.HttpMethod -ne 'POST') { Send-Response $ctx 405 '{"error":"POST only"}'; break }
                    $reader = New-Object IO.StreamReader($req.InputStream, [Text.Encoding]::UTF8)
                    $payload = $reader.ReadToEnd() | ConvertFrom-Json
                    $problems = Test-SubmissionShape -Submission $payload
                    if ($problems.Count -gt 0) { Send-Response $ctx 400 (@{ error = ($problems -join '; ') } | ConvertTo-Json); break }

                    $id = [guid]::NewGuid().ToString('N')
                    $sub = [ordered]@{
                        submissionId = $id
                        submittedUtc = (Get-Date).ToUniversalTime().ToString('o')
                        email        = [string]$payload.email
                        name         = [string]$payload.name
                        role         = [string]$payload.role
                        sessionKeys  = @($payload.sessionKeys)
                        machine      = $userContext.machine
                        userName     = $userContext.userName
                        schemaVersion = 1
                    }
                    # Create-only write: unique name, written under a temp name, then renamed so ingest never reads it half-written.
                    $name = '{0:yyyyMMddHHmmssfff}_{1}.json' -f (Get-Date).ToUniversalTime(), $id
                    $tmp = Join-Path $paths.Inbox ($name + '.part')
                    [IO.File]::WriteAllText($tmp, ($sub | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding($false)))
                    [IO.File]::Move($tmp, (Join-Path $paths.Inbox $name))
                    Write-SchedulerLog -Dir $paths.Logs -Component 'watcher' -Message "submitted $id ($(@($payload.sessionKeys).Count) sessions)"
                    Send-Response $ctx 202 (@{ submissionId = $id; state = 'Pending' } | ConvertTo-Json)
                    break
                }
                default {
                    # Static files from <share>\web (path traversal blocked).
                    $rel = $path.TrimStart('/')
                    if ($rel -eq '') { $rel = 'index.html' }
                    $full = [IO.Path]::GetFullPath((Join-Path $paths.Web $rel))
                    if (-not $full.StartsWith([IO.Path]::GetFullPath($paths.Web), [StringComparison]::OrdinalIgnoreCase)) { Send-Response $ctx 403 '{"error":"forbidden"}' }
                    elseif (Test-Path -LiteralPath $full -PathType Leaf) { Send-File $ctx $full }
                    else { Send-Response $ctx 404 '{"error":"not found"}' }
                }
            }
        } catch [OperationCanceledException] { throw }
        catch {
            Write-SchedulerLog -Dir $paths.Logs -Component 'watcher' -Message "request error: $($_.Exception.Message)"
            try { Send-Response $ctx 500 '{"error":"watcher error"}' } catch { }
        }
    }
} catch [OperationCanceledException] {
    Write-SchedulerLog -Dir $paths.Logs -Component 'watcher' -Message 'idle timeout, exiting'
} finally {
    $listener.Stop(); $listener.Close()
}

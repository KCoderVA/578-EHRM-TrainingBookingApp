# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Static checks that every script will load in Windows PowerShell 5.1 (the VA workstation default), plus repo
  hygiene: license headers, valid JSON, and no non-ASCII text in BOM-less .ps1 files (5.1 would misread it).
.DESCRIPTION
  Runs anywhere (PowerShell 7 on Linux included): it parses each file with the PowerShell parser and looks for
  syntax, parameters and .NET calls that only exist in PowerShell 7 / .NET Core. Returns the problem list and
  exits 1 when there are problems.
.EXAMPLE
  .\tests\Test-WindowsPowerShellCompat.ps1
.NOTES
  Version 0.3.0.
#>
[CmdletBinding()]
param([string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path, [switch]$PassThru)

$problems = New-Object System.Collections.ArrayList
function Add-Problem([string]$File, [int]$Line, [string]$Text) { [void]$problems.Add([pscustomobject]@{ File = $File.Substring($Root.Length).TrimStart('\', '/'); Line = $Line; Problem = $Text }) }

$skip = '[\\/](reference|archive|local|node_modules)[\\/]'
$ps1 = @(Get-ChildItem -LiteralPath $Root -Recurse -File -Include '*.ps1', '*.psm1' | Where-Object { $_.FullName -notmatch $skip })

$paramRules = @(
    @{ Cmd = 'ConvertFrom-Json'; Params = 'AsHashtable', 'Depth', 'NoEnumerate', 'DateKind' },
    @{ Cmd = 'ConvertTo-Json'; Params = 'AsArray', 'EscapeHandling' },
    @{ Cmd = 'ForEach-Object'; Params = 'Parallel', 'ThrottleLimit', 'AsJob' },
    @{ Cmd = 'Join-Path'; Params = 'AdditionalChildPath' },
    @{ Cmd = 'Get-Content'; Params = 'AsByteStream' },
    @{ Cmd = 'Set-Content'; Params = 'AsByteStream' },
    @{ Cmd = 'Split-Path'; Params = 'LeafBase', 'Extension'; Ok = 'Leaf' },
    @{ Cmd = 'Invoke-WebRequest'; Params = 'SkipCertificateCheck', 'SslProtocol', 'Authentication', 'Resume', 'SkipHttpErrorCheck' },
    @{ Cmd = 'Invoke-RestMethod'; Params = 'SkipCertificateCheck', 'SslProtocol', 'Authentication', 'Resume', 'SkipHttpErrorCheck', 'StatusCodeVariable' },
    @{ Cmd = 'Start-Process'; Params = 'Environment' },
    @{ Cmd = 'Get-Date'; Params = 'AsUTC', 'UnixTimeSeconds' },
    @{ Cmd = 'Select-String'; Params = 'Raw', 'NoEmphasis' }
)
$ps7Commands = 'Test-Json', 'Get-Error', 'ConvertFrom-Markdown', 'Get-Uptime', 'Remove-Alias', 'Join-String', 'ConvertTo-CliXml'
$encodingsPs7 = 'utf8NoBOM', 'utf8BOM', 'ansi'
$textRules = @(
    @{ Rx = '\[(System\.)?IO\.Path\]::GetRelativePath'; Msg = '[IO.Path]::GetRelativePath is .NET Core only' },
    @{ Rx = '\[(System\.)?Math\]::Clamp'; Msg = '[Math]::Clamp is .NET Core only' },
    @{ Rx = '::Move\([^()]*,[^()]*,[^()]*\)'; Msg = 'File/Directory.Move with an overwrite argument is .NET Core only' },
    @{ Rx = '\.(Contains|Replace|IndexOf)\([^()]*\[(System\.)?StringComparison\]'; Msg = 'String.Contains/Replace with StringComparison is .NET Core only' },
    @{ Rx = "\.Split\('[^']{2,}'\)|\.Split\(`"[^`"]{2,}`"\)"; Msg = 'String.Split("multi-char") splits on each character in .NET Framework; use -split' },
    @{ Rx = '\[(System\.)?Text\.Json'; Msg = 'System.Text.Json is not available in Windows PowerShell 5.1' },
    @{ Rx = '\$PSStyle\b'; Msg = '$PSStyle is PowerShell 7.2+' },
    @{ Rx = '\bclean\s*\{'; Msg = 'clean block is PowerShell 7.3+' }
)

foreach ($f in $ps1) {
    $bytes = [IO.File]::ReadAllBytes($f.FullName)
    $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    if (-not $hasBom) {
        for ($i = 0; $i -lt $bytes.Length; $i++) {
            if ($bytes[$i] -gt 127) {
                $line = 1 + @($bytes[0..$i] | Where-Object { $_ -eq 10 }).Count
                Add-Problem $f.FullName $line 'non-ASCII character in a file without a UTF-8 BOM (Windows PowerShell 5.1 reads it as ANSI)'
                break
            }
        }
    }
    $tokens = $null; $errs = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errs)
    foreach ($e in @($errs)) { Add-Problem $f.FullName $e.Extent.StartLineNumber ('parse error: ' + $e.Message) }
    $text = [IO.File]::ReadAllText($f.FullName)
    if ($text -notmatch 'Licensed under the Apache License') { Add-Problem $f.FullName 1 'missing Apache-2.0 license header' }

    $nodes = $ast.FindAll({ $true }, $true)
    foreach ($n in $nodes) {
        $t = $n.GetType().Name
        if ($t -in 'TernaryExpressionAst', 'PipelineChainAst') { Add-Problem $f.FullName $n.Extent.StartLineNumber "$t is PowerShell 7 only: $($n.Extent.Text.Substring(0, [Math]::Min(60, $n.Extent.Text.Length)))" }
        if ($t -eq 'BinaryExpressionAst' -and [string]$n.Operator -eq 'QuestionQuestion') { Add-Problem $f.FullName $n.Extent.StartLineNumber '?? is PowerShell 7 only' }
        if ($t -eq 'AssignmentStatementAst' -and [string]$n.Operator -eq 'QuestionQuestionEquals') { Add-Problem $f.FullName $n.Extent.StartLineNumber '??= is PowerShell 7 only' }
        if ($t -in 'MemberExpressionAst', 'InvokeMemberExpressionAst', 'IndexExpressionAst' -and $n.PSObject.Properties['NullConditional'] -and $n.NullConditional) { Add-Problem $f.FullName $n.Extent.StartLineNumber '?. / ?[] is PowerShell 7 only' }
        if ($t -eq 'CommandAst') {
            $name = $n.GetCommandName()
            if (-not $name) { continue }
            if ($name -in $ps7Commands) { Add-Problem $f.FullName $n.Extent.StartLineNumber "$name is PowerShell 7 only" }
            $used = @($n.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] } | ForEach-Object { $_.ParameterName })
            foreach ($r in $paramRules) {
                if ($name -ne $r.Cmd) { continue }
                foreach ($u in $used) {
                    if ($r.ContainsKey('Ok') -and @($r.Ok) -contains $u) { continue }   # a full 5.1 parameter name that prefixes a 7-only one
                    foreach ($bad in $r.Params) { if ($bad -like "$u*" -and $u.Length -ge 3) { Add-Problem $f.FullName $n.Extent.StartLineNumber "$name -$bad is PowerShell 7 only" } } }
            }
            if ($name -eq 'Join-Path') {
                $positional = @($n.CommandElements | Select-Object -Skip 1 | Where-Object { $_ -isnot [System.Management.Automation.Language.CommandParameterAst] })
                if ($positional.Count -gt 2) { Add-Problem $f.FullName $n.Extent.StartLineNumber 'Join-Path with more than two path parts is PowerShell 7 only' }
            }
            for ($i = 0; $i -lt $n.CommandElements.Count - 1; $i++) {
                $el = $n.CommandElements[$i]
                if ($el -is [System.Management.Automation.Language.CommandParameterAst] -and $el.ParameterName -eq 'Encoding') {
                    $v = $n.CommandElements[$i + 1].Extent.Text.Trim("'", '"')
                    if ($v -in $encodingsPs7) { Add-Problem $f.FullName $n.Extent.StartLineNumber "-Encoding $v is PowerShell 7 only" }
                }
            }
        }
    }
    if ($f.FullName -eq $PSCommandPath) { continue }
    $lines = $text -split "`n"
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if ($l.TrimStart().StartsWith('#')) { continue }
        foreach ($r in $textRules) { if ($l -match $r.Rx) { Add-Problem $f.FullName ($i + 1) $r.Msg } }
    }
}

# Other source files: license headers and valid JSON.
foreach ($f in @(Get-ChildItem -LiteralPath $Root -Recurse -File -Include '*.js', '*.bat', '*.cmd' | Where-Object { $_.FullName -notmatch $skip })) {
    if ([IO.File]::ReadAllText($f.FullName) -notmatch 'Licensed under the Apache License') { Add-Problem $f.FullName 1 'missing Apache-2.0 license header' }
}
foreach ($f in @(Get-ChildItem -LiteralPath $Root -Recurse -File -Include '*.json' | Where-Object { $_.FullName -notmatch $skip })) {
    try { $null = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($f.FullName)) } catch { Add-Problem $f.FullName 1 ('invalid JSON: ' + $_.Exception.Message) }
}

if ($problems.Count -eq 0) { Write-Host ("Compatibility check: {0} PowerShell files, no problems." -f $ps1.Count) -ForegroundColor Green }
else { $problems | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Host }
if ($PassThru) { return $problems }
if ($problems.Count -gt 0) { exit 1 }

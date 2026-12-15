#Requires -Version 7.0
<#
    Copyright 2026-12-11 Coder, Kyle J. (github.com/KCoderVA)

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
    Converts the root CHANGELOG.md into a Power Fx HtmlText formula for the canvas app's
    ReleaseNotes (Help) screen control htmlText_releaseNotes.

.DESCRIPTION
    1. Locates the repository root by walking up from this script's folder to the folder that
       contains both VERSION and .git.
    2. Parses CHANGELOG.md (Keep a Changelog layout): "## [x.y.z] - date" version headings,
       "### Added/Changed/Fixed/Removed/Notes/Validation" sections, "> " note blocks, nested
       "-" / "*" bullets with continuation lines, plain paragraphs, **bold**, *italic*,
       `code` and [text](url) links. "---" separators are dropped.
    3. Skips the "(Add ... before the next release.)" placeholder bullets, and any section or
       version (for example an empty [Unreleased]) that has nothing left to show.
    4. Emits HTML that uses the same .cl CSS classes as the original hand-built release notes
       (colour-coded section headings, blue version banners, grey Unreleased banner).
       Everything is HTML-encoded and attributes use single quotes, so the whole document is
       one Power Fx string literal with no embedded double quotes.
    5. Writes the formula (starting with "=") to -OutFile, and optionally copies it to the
       clipboard and/or replaces the HtmlText property of -ControlName inside -PaYamlPath
       (for example a Canvas Authoring sync folder's ReleaseNotes.pa.yaml before compiling).

    Relative links in the changelog (for example [src/](src/)) are pointed at -RepoBlobUrl so
    they open on the public mirror instead of breaking inside the app.

.PARAMETER ChangelogPath
    Markdown file to convert. Default: <repo root>\CHANGELOG.md.

.PARAMETER OutFile
    Where to write the formula. Default: <repo root>\tmp\releaseNotes\releaseNotesHtmlText.txt
    (tmp\ is git-ignored).

.PARAMETER MaxVersions
    Number of released versions to include, newest first (Unreleased is extra). 0 = all.
    Default 12. Older entries are replaced by a link to the full CHANGELOG.

.PARAMETER RepoBlobUrl
    Base URL for relative links and the "full changelog" link.
    Default: https://github.com/KCoderVA/578-EHRM-TrainingBookingApp/blob/main

.PARAMETER PaYamlPath
    Optional .pa.yaml file to patch in place (UTF-8 without BOM, LF endings).

.PARAMETER ControlName
    Control whose HtmlText property is replaced in -PaYamlPath. Default htmlText_releaseNotes.

.PARAMETER CopyToClipboard
    Also copy the formula to the clipboard (paste it into the HtmlText property in Studio).

.EXAMPLE
    .\Convert-ChangelogToPowerFxHtml.ps1 -CopyToClipboard

.EXAMPLE
    .\Convert-ChangelogToPowerFxHtml.ps1 -MaxVersions 0 -PaYamlPath C:\work\appSync\ReleaseNotes.pa.yaml
#>
[CmdletBinding()]
param(
    [string]$ChangelogPath,
    [string]$OutFile,
    [ValidateRange(0, 1000)][int]$MaxVersions = 12,
    [string]$RepoBlobUrl = 'https://github.com/KCoderVA/578-EHRM-TrainingBookingApp/blob/main',
    [string]$PaYamlPath,
    [string]$ControlName = 'htmlText_releaseNotes',
    [switch]$CopyToClipboard
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Find-RepoRoot([string]$start) {
    $dir = Get-Item -LiteralPath $start
    while ($dir) {
        if ((Test-Path -LiteralPath (Join-Path $dir.FullName 'VERSION')) -and
            (Test-Path -LiteralPath (Join-Path $dir.FullName '.git'))) { return $dir.FullName }
        $dir = $dir.Parent
    }
    throw "Repository root (folder containing VERSION and .git) not found above $start"
}

$repoRoot = Find-RepoRoot $PSScriptRoot
if (-not $ChangelogPath) { $ChangelogPath = Join-Path $repoRoot 'CHANGELOG.md' }
if (-not $OutFile) { $OutFile = Join-Path $repoRoot 'tmp\releaseNotes\releaseNotesHtmlText.txt' }
$RepoBlobUrl = $RepoBlobUrl.TrimEnd('/')

function ConvertTo-HtmlText([string]$s) {
    $s.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;')
}

function Resolve-Href([string]$url) {
    if ($url -notmatch '^(https?:|mailto:|#)') { $url = "$RepoBlobUrl/" + $url.TrimStart('.', '/') }
    $url.Replace("'", '%27').Replace('"', '%22').Replace('&', '&amp;').Replace(' ', '%20')
}

# Inline markdown -> HTML. Code spans and links are swapped for tokens first so their
# contents are not touched by the bold/italic rules.
function Convert-Inline([string]$text) {
    $tokens = [System.Collections.Generic.List[string]]::new()
    $keep = { param($html) $tokens.Add($html); "`u{E000}$($tokens.Count - 1)`u{E001}" }

    $text = [regex]::Replace($text, '`([^`]+)`', { param($m) & $keep ('<code>' + (ConvertTo-HtmlText $m.Groups[1].Value) + '</code>') })
    $text = [regex]::Replace($text, '\[([^\]]+)\]\(([^)\s]+)\)', {
            param($m)
            # Labels may already hold code-span tokens; escape and bold them here instead of recursing.
            $label = [regex]::Replace((ConvertTo-HtmlText $m.Groups[1].Value), '\*\*(.+?)\*\*', '<b>$1</b>')
            & $keep ("<a href='" + (Resolve-Href $m.Groups[2].Value) + "'>" + $label + '</a>')
        })
    $text = ConvertTo-HtmlText $text
    $text = [regex]::Replace($text, '\*\*(.+?)\*\*', '<b>$1</b>')
    $text = [regex]::Replace($text, '(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])', '<i>$1</i>')
    while ($text.Contains("`u{E000}")) {
        $text = [regex]::Replace($text, "`u{E000}(\d+)`u{E001}", { param($m) $tokens[[int]$m.Groups[1].Value] })
    }
    $text
}

$sectionClass = @{ added = 'added'; changed = 'changed'; fixed = 'fixed'; removed = 'removed'; notes = 'notes'; validation = 'validation'; security = 'removed'; deprecated = 'fixed' }
$placeholder = '^\(Add .* before the next release\.\)$'

# ---- Parse into versions -> blocks ----------------------------------------------------------
$lines = (Get-Content -LiteralPath $ChangelogPath -Encoding utf8) -replace "`t", '    '
$versions = [System.Collections.Generic.List[object]]::new()
$current = $null
foreach ($line in $lines) {
    if ($line -match '^## \[([^\]]+)\](?:\s*-\s*(.+))?\s*$') {
        $current = [pscustomobject]@{ Name = $Matches[1]; Date = $Matches[2]; Lines = [System.Collections.Generic.List[string]]::new() }
        $versions.Add($current)
        continue
    }
    if ($current) { $current.Lines.Add($line) }
}
if ($versions.Count -eq 0) { throw "No '## [version]' headings found in $ChangelogPath" }

function Convert-VersionBody([System.Collections.Generic.List[string]]$body) {
    $out = [System.Text.StringBuilder]::new()
    $sections = [System.Collections.Generic.List[object]]::new()
    $section = [pscustomobject]@{ Heading = $null; Lines = [System.Collections.Generic.List[string]]::new() }
    $sections.Add($section)
    foreach ($l in $body) {
        if ($l -match '^###\s+(.+?)\s*$') {
            $section = [pscustomobject]@{ Heading = $Matches[1]; Lines = [System.Collections.Generic.List[string]]::new() }
            $sections.Add($section)
        }
        elseif ($l -notmatch '^\s*---+\s*$') { $section.Lines.Add($l) }
    }

    foreach ($sec in $sections) {
        $html = Convert-Blocks $sec.Lines
        if (-not $html) { continue }
        if ($sec.Heading) {
            $key = $sec.Heading.ToLowerInvariant()
            $cls = if ($sectionClass.ContainsKey($key)) { $sectionClass[$key] } else { 'notes' }
            [void]$out.Append("<h3 class='sec $cls'>" + (ConvertTo-HtmlText $sec.Heading) + "</h3>`n")
        }
        [void]$out.Append($html)
    }
    $out.ToString()
}

# Blocks inside one section: "> " notes, nested bullet lists, paragraphs.
function Convert-Blocks([System.Collections.Generic.List[string]]$block) {
    $sb = [System.Text.StringBuilder]::new()
    $note = [System.Collections.Generic.List[string]]::new()
    $para = [System.Collections.Generic.List[string]]::new()
    $stack = [System.Collections.Generic.Stack[int]]::new()   # indent of each open <ul>

    $flushPara = {
        if ($para.Count) { [void]$sb.Append('<p>' + (Convert-Inline ($para -join ' ')) + "</p>`n"); $para.Clear() }
    }
    $flushNote = {
        if ($note.Count) {
            $parts = (($note -join "`n") -split "`n\s*`n") | Where-Object { $_.Trim() } | ForEach-Object { Convert-Inline (($_ -split "`n") -join ' ') }
            if ($parts) { [void]$sb.Append("<div class='note'>" + ($parts -join '<br/><br/>') + "</div>`n") }
            $note.Clear()
        }
    }
    $closeAll = {
        while ($stack.Count -gt 0) { [void]$sb.Append("</li>`n</ul>`n"); [void]$stack.Pop() }
    }

    # Pre-pass: merge continuation lines into their bullet and drop placeholder bullets.
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($l in $block) {
        if ($l -match '^(\s*)[-*+]\s+(.*)$') {
            $items.Add([pscustomobject]@{ Kind = 'li'; Indent = $Matches[1].Length; Text = $Matches[2].Trim() })
        }
        elseif ($l -match '^\s*>\s?(.*)$') {
            $items.Add([pscustomobject]@{ Kind = 'note'; Indent = 0; Text = $Matches[1] })
        }
        elseif (-not $l.Trim()) {
            $items.Add([pscustomobject]@{ Kind = 'blank'; Indent = 0; Text = '' })
        }
        elseif ($items.Count -and $items[-1].Kind -eq 'li' -and $l -match '^\s+\S') {
            $items[-1].Text += ' ' + $l.Trim()
        }
        elseif ($items.Count -and $items[-1].Kind -eq 'para') {
            $items[-1].Text += ' ' + $l.Trim()
        }
        else {
            $items.Add([pscustomobject]@{ Kind = 'para'; Indent = 0; Text = $l.Trim() })
        }
    }
    $items = @($items | Where-Object { -not ($_.Kind -eq 'li' -and $_.Text -match $placeholder) })

    foreach ($it in $items) {
        switch ($it.Kind) {
            'note' { & $closeAll; & $flushPara; $note.Add($it.Text) }
            'blank' { & $flushPara; if ($note.Count) { $note.Add('') } }
            'para' { & $closeAll; & $flushNote; $para.Add($it.Text) }
            'li' {
                & $flushNote; & $flushPara
                $ind = $it.Indent
                if ($stack.Count -eq 0 -or $ind -gt $stack.Peek()) {
                    [void]$sb.Append("<ul>`n"); $stack.Push($ind)
                }
                else {
                    while ($stack.Count -gt 1 -and $ind -lt $stack.Peek()) { [void]$sb.Append("</li>`n</ul>`n"); [void]$stack.Pop() }
                    [void]$sb.Append("</li>`n")
                }
                [void]$sb.Append('<li>' + (Convert-Inline $it.Text))
            }
        }
    }
    & $closeAll; & $flushPara; & $flushNote
    $result = $sb.ToString().Trim()
    if ($result) { $result + "`n" } else { '' }
}

# ---- Build the document ---------------------------------------------------------------------
$released = @($versions | Where-Object { $_.Name -notmatch '^unreleased$' })
$selected = [System.Collections.Generic.List[object]]::new()
$unrel = $versions | Where-Object { $_.Name -match '^unreleased$' } | Select-Object -First 1
if ($unrel) { $selected.Add($unrel) }
$take = if ($MaxVersions -eq 0) { $released.Count } else { [Math]::Min($MaxVersions, $released.Count) }
$released | Select-Object -First $take | ForEach-Object { $selected.Add($_) }

$css = @'
<style>
.cl, .cl div, .cl p, .cl li, .cl h1, .cl h2, .cl h3 { font-family:'Segoe UI', Arial, sans-serif; }
.cl { color:#1b1b1b; padding:10px; font-size:13px; line-height:1.45; }
.cl h1.title { color:#005ea2; font-size:20px; margin:0 0 4px 0; }
.cl p.intro { color:#3d3d3d; margin:0 0 6px 0; }
.cl p.meta { color:#6b6b6b; font-size:12px; margin:0 0 14px 0; }
.cl h2.ver { color:#ffffff; background:#005ea2; padding:6px 10px; border-radius:4px; margin:20px 0 8px 0; font-size:16px; }
.cl h2.ver .date { font-weight:normal; font-size:13px; opacity:0.9; }
.cl h2.unrel { background:#6b6b6b; }
.cl div.note { background:#eef5fb; border-left:4px solid #4f9ad6; padding:8px 12px; margin:0 0 10px 0; border-radius:4px; color:#3d3d3d; }
.cl h3.sec { margin:12px 0 2px 0; font-size:12px; text-transform:uppercase; letter-spacing:0.04em; }
.cl h3.added { color:#2e8540; }
.cl h3.changed { color:#005ea2; }
.cl h3.fixed { color:#b8860b; }
.cl h3.removed { color:#b50909; }
.cl h3.notes { color:#6b6b6b; }
.cl h3.validation { color:#1a7f7f; }
.cl ul { margin:2px 0 10px 0; padding-left:20px; }
.cl ul ul { margin:3px 0 3px 0; }
.cl li { margin:3px 0; }
.cl code { background:#f0f0f0; padding:0 3px; border-radius:3px; font-family:Consolas,'Courier New',monospace; font-size:12px; color:#333333; }
.cl a { color:#005ea2; }
.cl hr { border:0; border-top:1px solid #d9d9d9; margin:16px 0; }
</style>
'@

$fullLink = "$RepoBlobUrl/CHANGELOG.md"
$projVersion = (Get-Content -LiteralPath (Join-Path $repoRoot 'VERSION') -Raw).Trim()
$shown = $take
$doc = [System.Text.StringBuilder]::new()
[void]$doc.Append($css + "`n<div class='cl'>`n")
[void]$doc.Append("<h1 class='title'>578 EHRM Training App &mdash; Release Notes</h1>`n")
[void]$doc.Append("<p class='intro'>Developer-facing change history from the repository <code>CHANGELOG.md</code> (<a href='https://keepachangelog.com/en/1.0.0/'>Keep a Changelog</a> format, <a href='https://semver.org/spec/v2.0.0.html'>Semantic Versioning</a>). Project version <b>$(ConvertTo-HtmlText $projVersion)</b>.</p>`n")
[void]$doc.Append("<p class='meta'>Showing the newest $shown of $($released.Count) released versions. Generated $(Get-Date -Format 'yyyy-MM-dd') by <code>Convert-ChangelogToPowerFxHtml.ps1</code>. <a href='$(Resolve-Href $fullLink)'>Open the full CHANGELOG</a>.</p>`n<hr/>`n")

foreach ($v in $selected) {
    $body = Convert-VersionBody $v.Lines
    $isUnrel = $v.Name -match '^unreleased$'
    if ($isUnrel -and -not $body.Trim()) { continue }
    $cls = if ($isUnrel) { 'ver unrel' } else { 'ver' }
    $date = if ($v.Date) { " <span class='date'>&mdash; $(ConvertTo-HtmlText $v.Date.Trim())</span>" } else { '' }
    [void]$doc.Append("`n<h2 class='$cls'>[$(ConvertTo-HtmlText $v.Name)]$date</h2>`n")
    [void]$doc.Append($body)
}

if ($take -lt $released.Count) {
    [void]$doc.Append("`n<hr/>`n<p class='meta'>$($released.Count - $take) older versions (back to [$(ConvertTo-HtmlText $released[-1].Name)]) are in the <a href='$(Resolve-Href $fullLink)'>full CHANGELOG</a>.</p>`n")
}
[void]$doc.Append("`n<p class='meta' style='margin-top:16px;'>578 EHRM Training App &middot; Edward Hines Jr. VA Hospital (Station 578) &middot; VISN 12 &middot; Apache-2.0</p>`n</div>")

$html = $doc.ToString()
if ($html.Contains('"')) { throw 'Internal error: generated HTML contains a double quote.' }
$formula = '="' + $html + '"'

# ---- Outputs --------------------------------------------------------------------------------
$utf8 = [System.Text.UTF8Encoding]::new($false)
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $OutFile) | Out-Null
[System.IO.File]::WriteAllText($OutFile, ($formula -replace "`r`n", "`n"), $utf8)
Write-Host ("Wrote {0:N0} characters ({1} of {2} released versions) to {3}" -f $formula.Length, $take, $released.Count, $OutFile)

if ($CopyToClipboard) { Set-Clipboard -Value $formula; Write-Host 'Copied the formula to the clipboard.' }

if ($PaYamlPath) {
    $yaml = [System.IO.File]::ReadAllText($PaYamlPath) -replace "`r`n", "`n"
    $ylines = [System.Collections.Generic.List[string]]($yaml -split "`n")
    $ctl = -1
    for ($i = 0; $i -lt $ylines.Count; $i++) { if ($ylines[$i] -match "^\s*-\s+$([regex]::Escape($ControlName)):\s*$") { $ctl = $i; break } }
    if ($ctl -lt 0) { throw "Control '$ControlName' not found in $PaYamlPath" }
    $ctlIndent = ($ylines[$ctl] -replace '^(\s*).*', '$1').Length
    $prop = -1
    for ($i = $ctl + 1; $i -lt $ylines.Count; $i++) {
        $ind = ($ylines[$i] -replace '^(\s*).*', '$1').Length
        if ($ylines[$i].Trim() -and $ind -le $ctlIndent) { break }
        if ($ylines[$i] -match '^\s*HtmlText:') { $prop = $i; break }
    }
    if ($prop -lt 0) { throw "HtmlText property of '$ControlName' not found in $PaYamlPath" }
    $propIndent = ($ylines[$prop] -replace '^(\s*).*', '$1').Length
    $end = $prop + 1
    while ($end -lt $ylines.Count -and (-not $ylines[$end].Trim() -or (($ylines[$end] -replace '^(\s*).*', '$1').Length -gt $propIndent))) { $end++ }
    $pad = ' ' * ($propIndent + 2)
    $newBlock = @((' ' * $propIndent) + 'HtmlText: |-') + @(($formula -split "`n") | ForEach-Object { if ($_.Length) { $pad + $_ } else { '' } })
    $ylines.RemoveRange($prop, $end - $prop)
    $ylines.InsertRange($prop, [string[]]$newBlock)
    [System.IO.File]::WriteAllText($PaYamlPath, ($ylines -join "`n"), $utf8)
    Write-Host "Replaced $ControlName.HtmlText in $PaYamlPath"
}

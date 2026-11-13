# =============================================================================
#  pre-push.ps1 - repository pre-push validation hook (re-enabled v1.1.20)
# -----------------------------------------------------------------------------
#  Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
#  Licensed under the Apache License, Version 2.0 (the "License");
#  you may not use this file except in compliance with the License.
#  You may obtain a copy of the License at
#
#      http://www.apache.org/licenses/LICENSE-2.0
#
#  Unless required by applicable law or agreed to in writing, software
#  distributed under the License is distributed on an "AS IS" BASIS,
#  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
#  See the License for the specific language governing permissions and
#  limitations under the License.
# -----------------------------------------------------------------------------
#  Location: src/scripts/pwsh/gitHooks/pre-push.ps1 (tracked SOURCE only - Git
#  never runs it until you install the extension-less wrapper below in
#  .git/hooks/pre-push; see src/scripts/README.md -> "Git hooks"):
#
#      #!/bin/sh
#      exec pwsh -NoProfile -File "$(git rev-parse --show-toplevel)/src/scripts/pwsh/gitHooks/pre-push.ps1"
#
#  Runs before each push. Lightweight, non-fatal consistency checks so a release
#  push doesn't go out with mismatched version metadata. WARN-only by default;
#  set $StrictMode = $true to make the version/CHANGELOG mismatch blocking.
#  Note: between releases VERSION is already bumped while the newest CHANGELOG
#  release entry still names the previous version, so the CHANGELOG warning is
#  expected until the next release entry is written.
#  Skip the hook for one push with: git push --no-verify
# =============================================================================
$ErrorActionPreference = 'Stop'
$StrictMode = $false
$repoRoot = (git rev-parse --show-toplevel) 2>$null
if (-not $repoRoot) { exit 0 }

$warn = 0

# ---- Check 1: VERSION exists and is SemVer ---------------------------------
$versionPath = Join-Path $repoRoot 'VERSION'
if (-not (Test-Path -LiteralPath $versionPath)) {
    Write-Host "[pre-push] WARN: VERSION file not found." -ForegroundColor Yellow
    $warn++
} else {
    $version = (Get-Content -LiteralPath $versionPath -Raw).Trim()
    if ($version -notmatch '^\d+\.\d+\.\d+$') {
        Write-Host "[pre-push] WARN: VERSION '$version' is not MAJOR.MINOR.PATCH." -ForegroundColor Yellow
        $warn++
    }

    # ---- Check 2: top CHANGELOG entry matches VERSION ----------------------
    $changelogPath = Join-Path $repoRoot 'CHANGELOG.md'
    if (Test-Path -LiteralPath $changelogPath) {
        $firstEntry = Select-String -LiteralPath $changelogPath -Pattern '^\s*##\s*\[(\d+\.\d+\.\d+)\]' |
            Select-Object -First 1
        if ($firstEntry -and $firstEntry.Matches[0].Groups[1].Value -ne $version) {
            Write-Host "[pre-push] WARN: newest CHANGELOG entry [$($firstEntry.Matches[0].Groups[1].Value)] != VERSION ($version)." -ForegroundColor Yellow
            $warn++
        }
    }
}

# ---- Check 3: no dist/ build artifacts tracked -----------------------------
$trackedDist = @(git ls-files 'dist/**') | Where-Object { $_ }
if ($trackedDist.Count -gt 0) {
    Write-Host "[pre-push] WARN: $($trackedDist.Count) file(s) under dist/ are tracked (should be git-ignored)." -ForegroundColor Yellow
    $warn++
}

if ($warn -gt 0 -and $StrictMode) {
    Write-Host "[pre-push] Push blocked ($warn warning(s), StrictMode on)." -ForegroundColor Red
    exit 1
}
if ($warn -eq 0) { Write-Host "[pre-push] OK" -ForegroundColor Green }
exit 0

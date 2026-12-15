#Requires -Version 7
# Copyright 2026-07-10 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# PURPOSE:
#   After a {placeholder-replaceThis} cycle completes (via {placeholder-replaceThis} 
#   or {placeholder-replaceThis}), this script performs three actions in sequence:
#     1. {placeholder-replaceThis}  — {placeholder-replaceThis}
#     2. {placeholder-replaceThis}   — {placeholder-replaceThis}
#     3. {placeholder-replaceThis} — {placeholder-replaceThis}
#
# PORTABILITY:
#   Run from any repo root that follows the standard directory convention:
#     .\VERSION
#     .\src\scripts\pwsh\         — live artifacts ({placeholder-replaceThis}, etc.)
#     .{placeholder-replaceThis}  — {placeholder-replaceThis}
#     .\archive\src\scripts\pwsh\ — long-term archive (gitignored/local-only)
#
# USAGE:
#   {placeholder-replaceThis} calls this with -ReleasedVersion. Standalone runs may
#   omit it; the released version is then derived as VERSION minus one patch.
#   Safe to re-run: if the released drafts were already rotated, it exits cleanly.	

	param(
		[string]$ReleasedVersion
	)

	# Halt on any error (cmdlets and, in PS 7.3+, native commands)
	$ErrorActionPreference               = 'Stop'
	$PSNativeCommandUseErrorActionPreference = $true

	# ── Output helpers ────────────────────────────────────────────────────────────
	function Step { param([string]$Msg) Write-Host "`n── $Msg" -ForegroundColor Cyan  }
	function Done { param([string]$Msg) Write-Host "   ✓  $Msg" -ForegroundColor Green }
	function Warn { param([string]$Msg) Write-Host "   ⚠  $Msg" -ForegroundColor Yellow }

	# Always operate from the repo root (this file lives in <repo>\docs\release-notes\releaseTemplates\).
	if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
		Set-Location -LiteralPath (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..\..')).Path
	}

# ═════════════════════════════════════════════════════════════════════════════
# PHASE 1 — Validate prerequisites & resolve paths
# ═════════════════════════════════════════════════════════════════════════════
	Step "Validating prerequisites"

	if (-not (Test-Path ".\VERSION")) {
		throw ".\VERSION not found — run this script from the repo root."
	}

	$DateStamp = Get-Date -Format "yyyy.MM.dd" ## e.g. "2026.09.29"
	$NextVer     = (Get-Content -Raw ".\VERSION").Trim()
	$NextTag     = "v$NextVer"
	if ($NextVer -notmatch '^\d+\.\d+\.\d+$') {
		throw "VERSION '$NextVer' is not a valid MAJOR.MINOR.PATCH version."
	}
	if ([string]::IsNullOrWhiteSpace($ReleasedVersion)) {
		$nextParts = $NextVer.Split('.')
		if ([int]$nextParts[2] -lt 1) {
			throw "Cannot derive the released version from VERSION '$NextVer' (patch is 0) — pass -ReleasedVersion X.Y.Z."
		}
		$ReleasedVersion = "$($nextParts[0]).$($nextParts[1]).$([int]$nextParts[2] - 1)"
	}
	$ReleasedVer = $ReleasedVersion.Trim().TrimStart('v')
	if ($ReleasedVer -eq $NextVer) {
		throw "VERSION ($NextVer) still equals the released version — bump VERSION before archiving."
	}
	
	$DateStamp = Get-Date -Format "yyyy.MM.dd"
	$ReleasedTag = "v$ReleasedVer"
	$LiveDir     = ".\src\powerApps"
	$newCanvasDir_msapp = "$LiveDir\.msapp"
	$newCanvasDir_unpackedDefault = "$LiveDir\.unpacked\layoutDefault"
	$newCanvasDir_unpackedSourceCode = "$LiveDir\.unpacked\layoutSourceCode"
	$ArchiveDir  = ".\archive\src\powerApps"
	$projectName = "578EHRMTrainingApp"
	$projectName_prefixed = "_$projectName"
	$newCanvas_msappName = "$DateStamp$projectName_prefixed.msapp"
	$newCanvas_msappFullPath = Join-Path -Path $newCanvasDir_msapp $newCanvas_msappName
	
	Test-Path

	newCanvasApp_parent = "C:\Users\VHAHINCoderK1\OneDrive - Department of Veterans Affairs\Desktop\2026.11.13_PowerApps\";
	newCanvasApp_msapp = "C:\Users\VHAHINCoderK1\OneDrive - Department of Veterans Affairs\Desktop\2026.11.13_PowerApps\.msapp\";
	newCanvasApp_unpackedDefault = "C:\Users\VHAHINCoderK1\OneDrive - Department of Veterans Affairs\Desktop\2026.11.13_PowerApps\.unpacked\layoutDefault\";
	newCanvasApp_unpackedSourceCode = "C:\Users\VHAHINCoderK1\OneDrive - Department of Veterans Affairs\Desktop\2026.11.13_PowerApps\.unpacked\layoutSourceCode\";


# ═════════════════════════════════════════════════════════════════════════════
# PHASE 1 — Trigger the 'postEnterpriseCommitArchival.ps1' script
# ═════════════════════════════════════════════════════════════════════════════
Step "Auto-triggering the execution of the 'postEnterpriseCommitArchival.ps1' script, which will archive the previous release artifacts & reset the templates in preperation for the next release cycle"

& ".\docs\release-notes\releaseTemplates\postEnterpriseCommitArchival.ps1" -ReleasedVersion $ReleaseVer

Done "Phase 6"

newCanvasApp_parent = "C:\Users\VHAHINCoderK1\OneDrive - Department of Veterans Affairs\Desktop\2026.11.13_PowerApps\";
newCanvasApp_msapp = "C:\Users\VHAHINCoderK1\OneDrive - Department of Veterans Affairs\Desktop\2026.11.13_PowerApps\.msapp\";
newCanvasApp_unpackedDefault = "C:\Users\VHAHINCoderK1\OneDrive - Department of Veterans Affairs\Desktop\2026.11.13_PowerApps\.unpacked\layoutDefault\";
newCanvasApp_unpackedSourceCode = "C:\Users\VHAHINCoderK1\OneDrive - Department of Veterans Affairs\Desktop\2026.11.13_PowerApps\.unpacked\layoutSourceCode\";

test-path "C:\Users\VHAHINCoderK1\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup\Citrix Workspace.lnk";

pac canvas download --environment "e95f1b23-abaf-45ee-821d-b7ab251ab3bf" --name "d0958d55-fe85-425c-83f6-03c659bf4079" --file-name "C:\Users\VHAHINCoderK1\OneDrive - Department of Veterans Affairs\Desktop\2026.11.13_PowerApps\.msapp\v1.7.14_578EHRMTrainingApp.msapp";

pac canvas unpack --msapp "C:\Users\VHAHINCoderK1\OneDrive - Department of Veterans Affairs\Desktop\2026.10.28_PowerApps\.msapp\v1.6.21_578EHRMTrainingApp.msapp" --sources "C:\Users\VHAHINCoderK1\OneDrive - Department of Veterans Affairs\Desktop\2026.10.28_PowerApps\.unpacked\layoutSourceCode\" --layout SourceCode

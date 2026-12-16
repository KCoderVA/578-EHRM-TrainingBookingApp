# Standalone Network Self-Scheduler

**Version:** 0.3.0 (pre-alpha: built and tested locally, not yet piloted on VA workstations) · **License:** Apache-2.0
· **Parent project:** 578 EHRM Training App

Hospital staff double-click a shortcut on the shared network drive (`S:\`) and register for EHRM training classes
in the familiar Schedule Explorer page, with live seats, a waitlist and cancellation. Nothing is installed and no
admin rights are needed: it uses only Windows PowerShell 5.1 and the browser already on every workstation, and the
read + write access every employee has on the share. Each user's own PC does its own work, so there is no server to
run and no limit on simultaneous users from the design itself.

This folder is self-contained so it can later become its own GitHub repository.

## How it works

```text
Staff PC (each user, their own rights)                 S:\...\EHRMScheduler\  (staff: read + write)
--------------------------------------                 ------------------------------------------------
shortcut -> launcher\Launch-EHRM-Scheduler.bat
  -> Launch-Scheduler.ps1: free loopback port + one-time token
  -> watcher\Start-SchedulerWatcher.ps1 (hidden)  <--- reads web\ (page), config\, data\schedule.json,
       http://127.0.0.1:<port>/ (or localhost)          data\snapshots\sessions.json, data\registrations.ndjson
  -> browser opens index.html?t=<token>
       schedulerBridge.js: live seats, Submit, My Registrations, Cancel
User presses Submit -> watcher decides and writes:
  Option B   (primary): ticket in data\locks\queue -> data\locks\write.lock (atomic create) -> append ledger
                        -> republish snapshot -> answer Confirmed / Waitlisted #n at once
  Option A/C          : new file in data\inbox -> this watcher (C) or a scheduled job (A) takes data\locks\ingest.lock
                        -> append ledger -> republish snapshot -> answer (or the page polls /api/status)

Developer PC (this repo; never runs code from the share)
--------------------------------------------------------
scripts\deploy       Initialize-ShareLayout -> Publish-ToShare (publish.json hashes) -> New-StaffShortcut
scripts\data         New-ScheduleFromPage -Republish (sessions, seats, eligible roles from the page)
scripts\maintenance  Get-SchedulerHealth, Invoke-DailyMaintenance (backups), Start-IngestLoop (A/C)
scripts\reporting    Export-RegistrationsToCsv (SharePoint / Power BI)
scripts\testing      Test-WorkstationReadiness, Get-ReadinessSummary, Invoke-ShareStressTest
```

**Key rules** (details in `docs/decisions/`):
- Seats are **derived** from an append-only ledger (first come, first served; then a waitlist that moves up when
  someone cancels). No counter is ever incremented, so simultaneous submits cannot lose or double an update (ADR-002).
- Only small lock files are ever locked, using atomic file creation; data files are never held open (ADR-001).
- The page is the parent's generated page plus one `<script>` tag; without a running watcher it behaves exactly like
  the hosted page, including the Power App checkout (ADR-003).
- The watcher answers only this PC and only the page that holds its token; developer scripts never execute share code;
  published code is hashed so edits are detected (ADR-004).

## Two variants, compared live

| | Option B: soft-lock direct write | Hybrid A/C: inbox + ingest |
|---|---|---|
| Folder | `src/variants/optionB_softLock/share/` | `src/variants/optionAC_inboxIngest/share/` |
| Answer | immediate | immediate when this watcher can ingest, otherwise within seconds (page polls) |
| Status | primary | alternative |

Both variants share identical files (library, watcher, launcher, admin, web); only `lib\VariantWriter.ps1` and A/C's
`ingest\` differ. The pilot (`docs/runbooks/v0.3.0_pilotAndAbTestPlan.md`) decides which one goes live.

## Folder map

| Path | Purpose |
|---|---|
| `src/variants/<variant>/share/` | Exactly what is published to the share: `launcher\`, `watcher\`, `lib\`, `admin\`, `web\`, `config\`, (`ingest\`), empty `data\` and `logs\` |
| `scripts/common/DevCommon.ps1` | Shared helpers for developer scripts (settings, share root, variant, manifests, CSV) |
| `scripts/deploy/` | `Initialize-ShareLayout`, `Publish-ToShare`, `Set-CodeSignature`, `New-StaffShortcut` |
| `scripts/data/` | `New-ScheduleFromPage` (builds `data\schedule.json`), `Update-WebFromParent` (new page from the parent) |
| `scripts/maintenance/` | `Get-SchedulerHealth`, `Invoke-DailyMaintenance`, `Start-IngestLoop` (A/C) |
| `scripts/reporting/` | `Export-RegistrationsToCsv` (output git-ignored: contains names and e-mails) |
| `scripts/testing/` | `Test-WorkstationReadiness`, `Get-ReadinessSummary`, `Invoke-ShareStressTest` |
| `tests/` | `Invoke-SelfTests.ps1` (dependency-free runner), `Test-WindowsPowerShellCompat.ps1` (5.1 static check) |
| `config/` | `devSettings.template.json`; copy to `devSettings.local.json` (git-ignored) |
| `docs/decisions/` | ADR-001 write model, ADR-002 seat model, ADR-003 page bridge, ADR-004 operational security |
| `docs/runbooks/` | Deploy and operate; pilot and A/B test plan |
| `docs/reference/` | Share layout, data formats, config keys, watcher API |
| `docs/plans/`, `docs/research/` | Master plan with session log; feasibility/security; open questions |
| `docs/userGuides/` | Staff quick start (the staff page itself is `share/web/help.html`) |
| `reference/` | Frozen copies of parent-repo files this feature derives from (v1.8.43) |
| `.github/`, `.vscode/` | Agent instructions, PR template, lint workflow, VS Code workspace with tasks |

## Quick start (developer)

```powershell
Copy-Item config\devSettings.template.json config\devSettings.local.json     # set shareRoot and variant
pwsh -NoProfile -File tests\Invoke-SelfTests.ps1                              # all tests must pass
.\scripts\deploy\Initialize-ShareLayout.ps1                                   # folders + write probe
.\scripts\deploy\Publish-ToShare.ps1                                          # code + publish.json
.\scripts\data\New-ScheduleFromPage.ps1 -ShareRoot <share> -Republish         # sessions and seats
.\scripts\deploy\New-StaffShortcut.ps1 -Desktop                               # the staff shortcut (Windows)
.\scripts\maintenance\Get-SchedulerHealth.ps1                                 # 0 OK / 1 Warn / 2 Fail
```

Use a local folder as the share until the real path exists. Full steps, scheduling and rollback:
`docs/runbooks/v0.3.0_deployAndOperate.md`.

## Testing

| Command | What it covers |
|---|---|
| `pwsh -NoProfile -File tests/Invoke-SelfTests.ps1` (or `powershell.exe`) | 56 cases: identical shared files, seat model, ledger tracker, locks, both writers, concurrency (separate processes), the watcher over HTTP, developer scripts on a temporary share, plus the 5.1 compatibility check. About 3-5 minutes |
| `tests/Test-WindowsPowerShellCompat.ps1` | Static check that every script avoids PowerShell 6+ syntax and parameters and has the right file encoding |
| `scripts/testing/Invoke-ShareStressTest.ps1` | Multi-PC load test against a real **test** share (Prepare / Run / Verify / Reset) |
| Parent workflow `.github/workflows/standalone-selfscheduler-tests.yml` | Runs the suite on `windows-latest` with Windows PowerShell 5.1 and PowerShell 7 |

## Status

Built and tested on PowerShell 7.7 / Linux: all 56 tests and the 5.1 compatibility check pass; a browser run against
the option B watcher verified Confirmed, Waitlisted #1, My Registrations, Cancel and the Power App fallback.
**Not yet tested:** Windows PowerShell 5.1 at runtime (CI job waiting for approval), a real SMB share, a standard VA
user's listener rights, AppLocker / Constrained Language Mode, signing policy, the UNC shortcut warning, and browser
policy. Privacy acceptance of names and e-mails in the shared ledger is pending. See
`docs/plans/v0.3.0_masterPlan.md` and `docs/research/v0.3.0_openQuestions.md`.

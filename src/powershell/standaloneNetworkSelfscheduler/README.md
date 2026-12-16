# Standalone Network Self-Scheduler

**Version:** 0.2.0 (scaffold, pre-alpha) · **License:** Apache-2.0 · **Parent project:** 578 EHRM Training App

A self-contained, dependency-free way for hospital staff to browse and register for training sessions from a shortcut on a shared network drive (`S:\`). It uses only the Windows PowerShell and browser already on every workstation. The folder is written so it can later be split out into its own GitHub repository.

## How it works

```
Staff PC                                   S:\ share (staff: read + write)
--------                                   --------------------------------------------
double-click shortcut -> Launch-EHRM-Scheduler.bat
   -> Launch-Scheduler.ps1 (free port + token)
   -> Start-SchedulerWatcher.ps1  (127.0.0.1 only)   <- reads web\, data\snapshots\sessions.json,
   -> browser opens index.html                          data\users\<email>.json, data\status\<id>.json
User clicks Submit -> watcher writes ONE new file ->  data\inbox\<utc>_<guid>.json   (never edits shared files)

Developer / one scheduled machine (modify rights)
-------------------------------------------------
Invoke-SchedulerIngest.ps1  (single writer, lock file)
   inbox -> registrations.ndjson (append-only ledger) -> recount seats -> publish snapshots\sessions.json
```

> **Two variants are being built side by side** (ADR-001) because staff have read + write on the share: **B** (each watcher appends directly under a soft-lock queue, primary) and **hybrid A/C** (inbox + ingest). Live testing will pick one. The diagram below shows the A/C flow; in B the watcher itself runs the "decide seats, append, republish" step while holding `data\locks\write.lock`.

Key rules (A/C variant): staff never modify a shared file; seats are **counted from the ledger**, never incremented; only the ingest job writes, so there are no concurrent-write conflicts for any number of users.

## Folder map

| Path | Purpose |
|---|---|
| `src/variants/optionB_softLock/share/` | **Primary.** Complete share contents; the watcher writes directly to the ledger under a soft-lock queue |
| `src/variants/optionAC_inboxIngest/share/` | Alternative. Watcher drops one file per submit; an ingest job decides seats (hybrid A/C) |
| `scripts/deploy/` | `Initialize-ShareLayout.ps1`, `Publish-ToShare.ps1` (both support `-WhatIf` and `-Variant`) |
| `scripts/maintenance/` | `Start-IngestLoop.ps1` |
| `scripts/reporting/` | `Export-RegistrationsToCsv.ps1` (output is git-ignored; contains PII) |
| `config/` | `devSettings.template.json`; copy to `devSettings.local.json` (git-ignored) |
| `docs/` | Plans, research, decisions, user guides |
| `reference/` | Frozen duplicates of parent-repo files this feature derives from |
| `tests/` | Pester 5 tests |
| `.github/`, `.vscode/` | Repo automation, agent instructions, VS Code workspace |

## Quick start (developer)

1. `Copy-Item config/devSettings.template.json config/devSettings.local.json` and set `shareRoot` (use a local test folder until the real `S:\` path exists).
2. `scripts/deploy/Initialize-ShareLayout.ps1 -WhatIf`, then without `-WhatIf`.
3. `scripts/deploy/Publish-ToShare.ps1 -Variant optionB_softLock` (or `optionAC_inboxIngest`).
4. Copy a sessions snapshot into `<share>/data/snapshots/sessions.json` (see `sessions.sample.json`).
5. Option A/C only: `scripts/maintenance/Start-IngestLoop.ps1` on one machine.

## Status

Scaffold only. Tested on PowerShell 7 / Linux local disk: A/C 20 concurrent submits (18/2); B 30 concurrent processes vs 18 seats (18 confirmed, 12 waitlisted, no leftover locks, stale-lock recovery). **Not yet tested** on Windows PowerShell 5.1, on a locked-down VA workstation, or with Pester. `src/share/web/index.html` is still the unmodified parent copy and must be wired to the `/api` endpoints. See `docs/plans/v0.1.0_masterPlan.md` and `docs/research/v0.1.0_openQuestions.md`.

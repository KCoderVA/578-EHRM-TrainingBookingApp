# Standalone Network Self-Scheduler

**Version:** 0.1.0 (scaffold, pre-alpha) · **License:** Apache-2.0 · **Parent project:** 578 EHRM Training App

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

> **Design under review.** Early drafts wrongly assumed staff were read-only on the share. They are not (read + write), so the inbox/single-writer layout below is one candidate, not a settled decision. See ADR-001 and `docs/research/v0.1.0_openQuestions.md`.

Key rules (current prototype): staff never modify a shared file; seats are **counted from the ledger**, never incremented; only the ingest job writes, so there are no concurrent-write conflicts for any number of users.

## Folder map

| Path | Purpose |
|---|---|
| `src/share/` | Exactly what gets copied to the share (launcher, watcher, ingest, lib, web, config, data skeleton) |
| `scripts/deploy/` | `Initialize-ShareLayout.ps1`, `Publish-ToShare.ps1` (both support `-WhatIf`) |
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
3. `scripts/deploy/Publish-ToShare.ps1`.
4. Copy a sessions snapshot into `<share>/data/snapshots/sessions.json` (see `sessions.sample.json`).
5. `scripts/maintenance/Start-IngestLoop.ps1` on one machine.

## Status

Scaffold only. Smoke-tested on PowerShell 7 / Linux (20 concurrent submissions: 18 confirmed, 2 waitlisted, idempotent re-run). **Not yet tested** on Windows PowerShell 5.1, on a locked-down VA workstation, or with Pester. `src/share/web/index.html` is still the unmodified parent copy and must be wired to the `/api` endpoints. See `docs/plans/v0.1.0_masterPlan.md` and `docs/research/v0.1.0_openQuestions.md`.

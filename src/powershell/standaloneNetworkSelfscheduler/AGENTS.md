# Agent instructions: Standalone Network Self-Scheduler

- Scripts must run on **Windows PowerShell 5.1** with no modules to install: no `?:`, `??`, `-AsHashtable`, no `ForEach-Object -Parallel`.
- Use `/` in `Join-Path` strings so tests also run on pwsh/Linux. Use `Move-Item -Force` for atomic replace.
- Under `Set-StrictMode`, return arrays as `, @($x)`.
- Staff have read-only rights on the share. Only `Invoke-SchedulerIngest.ps1` may write ledger/snapshot/status/user files. The watcher may only create new files in `data/inbox`.
- Seat counts are always **recounted from the ledger**; never increment a stored counter.
- Never commit PII: ledgers, exports, `devSettings.local.json`, logs.
- Apache-2.0 header on every source file. Scripts that change state must support `-WhatIf`.
- Do not edit the parent repo from here; `reference/` holds frozen copies. Document decisions in `docs/decisions/`, log sessions in `docs/plans/`.
- Version in `VERSION` and `CHANGELOG.md` together.

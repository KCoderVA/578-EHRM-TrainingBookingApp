# Agent instructions: Standalone Network Self-Scheduler

- Scripts must run on **Windows PowerShell 5.1** with no modules to install: no `?:`, `??`, `-AsHashtable`, no `ForEach-Object -Parallel`.
- Use `/` in `Join-Path` strings so tests also run on pwsh/Linux. Use `Move-Item -Force` for atomic replace.
- Under `Set-StrictMode`, return arrays as `, @($x)`.
- **Correction (2026-12-16):** all employees have READ and WRITE on the share. The earlier read-only premise was wrong. The write model (inbox + single ingest writer vs. direct locked writes) is under re-evaluation; see `docs/decisions/v0.1.0_adr001_architecture.md`. Owner decision 2026-12-16: build BOTH, independently: `src/variants/optionB_softLock` (primary: watcher writes directly under a soft-lock queue) and `src/variants/optionAC_inboxIngest` (inbox + ingest, hybrid A/C). Variants are self-contained copies with their own config; do not share code between them. Live A/B testing later decides the winner.
- Seat counts are always **recounted from the ledger**; never increment a stored counter.
- Never commit PII: ledgers, exports, `devSettings.local.json`, logs.
- Apache-2.0 header on every source file. Scripts that change state must support `-WhatIf`.
- Do not edit the parent repo from here; `reference/` holds frozen copies. Document decisions in `docs/decisions/`, log sessions in `docs/plans/`.
- Version in `VERSION` and `CHANGELOG.md` together.

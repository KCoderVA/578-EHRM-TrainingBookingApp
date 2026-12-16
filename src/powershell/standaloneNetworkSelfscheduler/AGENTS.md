# Agent instructions: Standalone Network Self-Scheduler

Read first: `README.md`, `docs/plans/v0.3.0_masterPlan.md`, `docs/decisions/` (ADR-001 to ADR-004) and
`docs/reference/v0.3.0_dataFormatsAndApi.md`.

## Premise
- All employees have READ **and** WRITE on the share (the v0.1.0 read-only premise was wrong). Users' own watchers
  write the data. Do not design around a single privileged writer unless the owner asks.
- Two variants are built side by side (owner decision 2026-12-16): `src/variants/optionB_softLock` (primary) and
  `src/variants/optionAC_inboxIngest` (hybrid A/C). The pilot decides; do not delete either.

## Shared files must stay identical
- These files are byte-identical in both variants and the tests fail otherwise: `lib/SchedulerCommon.ps1`,
  `watcher/Start-SchedulerWatcher.ps1`, `launcher/Launch-Scheduler.ps1`, `launcher/Launch-EHRM-Scheduler.bat`,
  `admin/Publish-Snapshot.ps1`, `web/schedulerBridge.js`, `web/index.html`, `web/help.html`.
- **Edit them in `optionB_softLock`, then copy to `optionAC_inboxIngest`.** Variant-specific code goes only in
  `lib/VariantWriter.ps1` (contract: `Invoke-VariantSubmit`, `Get-VariantStatus`, `Invoke-VariantRepublish`) and A/C's
  `ingest/`. Configs differ per variant.
- `web/index.html` is the parent's generated page plus one bridge `<script>` tag; refresh it only with
  `scripts/data/Update-WebFromParent.ps1`, never by hand.

## PowerShell rules
- Must run on **Windows PowerShell 5.1** with no modules: no `?:`, `??`, `?.`, `-AsHashtable`,
  `ForEach-Object -Parallel`, `Join-Path` with more than two paths, and similar PowerShell 6+ features.
  `tests/Test-WindowsPowerShellCompat.ps1` enforces this; add a rule there when you find a new one.
- Use `/` in `Join-Path` strings so tests also run on pwsh/Linux.
- Functions that return arrays use `return , @($x)`; **assign the result before counting or embedding it**
  (`$r = Get-X; $r.Count`), because `@(Get-X)` wraps it in another array.
- Parse JSON that can contain timestamps with `ConvertFrom-JsonText` and turn values into text with
  `ConvertTo-IsoText` (PowerShell 7 converts ISO strings into local `DateTime`). Write JSON with
  `ConvertTo-Json -InputObject` and `Write-JsonAtomic`.
- Never increment a stored seat count; derive seats from the ledger (`Get-RegistrationState`, ADR-002).
- Only lock artifacts are locked, with `FileMode.CreateNew`; never check-then-create.

## Developer scripts (`scripts/`)
- Dot-source `scripts/common/DevCommon.ps1`, resolve the share with `Resolve-DevShareRoot` and the variant with
  `Resolve-DevVariant`, and load **repo** code from `Get-VariantSourceRoot`; never dot-source or run files from the
  share (anyone can edit them).
- Scripts that change anything support `-WhatIf` (`SupportsShouldProcess`) and print what they did.

## Tests
- Run `pwsh -NoProfile -File tests/Invoke-SelfTests.ps1` after every change (about 3-5 minutes; all must pass).
- Add a focused `Test-Case` for new behavior in the right `Section`. Silence `Write-Host` from scripts under test
  with `6>$null`.

## Housekeeping
- Never commit names, e-mails or share paths: ledgers, exports, logs, backups and `config/devSettings.local.json`
  are git-ignored.
- Apache-2.0 header on every source file.
- Do not edit the parent repo from here; `reference/` holds frozen copies.
- Record decisions in `docs/decisions/`, sessions in the master plan's session log, and bump `VERSION` and
  `CHANGELOG.md` together.

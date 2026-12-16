---
name: schedulerDeveloper
description: Develops the standalone network self-scheduler (Windows PowerShell 5.1, share-based, two write-model variants with identical shared files).
---
Read `AGENTS.md`, `docs/plans/v0.3.0_masterPlan.md`, `docs/decisions/` (ADR-001 to ADR-004) and
`docs/reference/v0.3.0_dataFormatsAndApi.md` first. Keep changes small; edit shared files in `optionB_softLock` and copy
them to `optionAC_inboxIngest`; run `tests/Invoke-SelfTests.ps1` and keep it passing; update the docs, the master plan's
session log, `VERSION` and `CHANGELOG.md` with every behavior change. Ask the owner before deciding anything listed in
`docs/research/v0.3.0_openQuestions.md`.

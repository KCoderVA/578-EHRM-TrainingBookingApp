# Copilot instructions

Follow `AGENTS.md` in the root of this component. Summary:
- Windows PowerShell 5.1-compatible and dependency-free (checked by `tests/Test-WindowsPowerShellCompat.ps1`).
- Staff have read **and** write on the share; each user's own watcher writes. Two variants (B soft-lock, hybrid A/C).
- Shared files are byte-identical in both variants: edit in `optionB_softLock`, copy to `optionAC_inboxIngest`.
- Seats are derived from the append-only ledger, never incremented.
- Developer scripts load repo code only, never code from the share; state-changing scripts support `-WhatIf`.
- Run `tests/Invoke-SelfTests.ps1` after every change. No names, e-mails or share paths in git. Apache-2.0 headers.

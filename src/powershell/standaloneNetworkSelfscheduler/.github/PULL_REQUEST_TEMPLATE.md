## Summary

## Affected areas
- [ ] launcher  - [ ] watcher  - [ ] lib (seat model / locks)  - [ ] variant writer (B / A/C)  - [ ] ingest
- [ ] web (bridge / page / help)  - [ ] developer scripts  - [ ] tests  - [ ] docs

## Checklist
- [ ] VERSION and CHANGELOG updated
- [ ] Shared files still identical in both variants (edited in B, copied to A/C)
- [ ] No PII, share paths or credentials committed
- [ ] `tests/Invoke-SelfTests.ps1` passes (note PowerShell version and OS)
- [ ] Works on Windows PowerShell 5.1 (CI job, or note how tested)

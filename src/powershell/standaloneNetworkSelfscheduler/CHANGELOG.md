# Changelog: Standalone Network Self-Scheduler

All notable changes to this component. Format: [Keep a Changelog](https://keepachangelog.com/en/1.0.0/); versions
follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html) and are independent of the parent project's version.

## [Unreleased]

### Added
- (Add changes here before the next release.)

## [0.3.0] - 2026-12-16

> Pre-alpha. The whole flow is built and tested locally (PowerShell 7 / Linux, browser end-to-end). Not yet run on a
> VA workstation, Windows PowerShell 5.1 at runtime, or the real share.

### Added
- **Derived seat model (ADR-002):** ledger schema v2 with `Register` and `Cancel` rows; Confirmed / Waitlisted (with
  position) computed from ledger order; multi-day classes decided as one unit; cancellation promotes the waitlist;
  rejections for unknown, closed, started (`registration.closeMinutesBefore`) or role-ineligible sessions; duplicates
  write nothing.
- **Incremental ledger tracker:** writers read only the bytes appended since their last look (with a tail check and
  torn-line hold-back), keeping the write lock to about 70-200 ms at 15,000 rows; warm-up before taking the lock.
- **Variant writer contract** (`lib/VariantWriter.ps1`: `Invoke-VariantSubmit`, `Get-VariantStatus`,
  `Invoke-VariantRepublish`), the only code that differs between the variants.
- **Option C:** in `hybrid` mode the user's own watcher ingests the inbox under `ingest.lock` and answers at once;
  status polls self-elect after `ingest.selfElectAfterSeconds`.
- **Page bridge (ADR-003):** `web/schedulerBridge.js` adds live seats, Submit registration, a result dialog,
  My Registrations with Cancel, Teams links from the share and keep-alive to the unchanged generated page; it is inert
  without a token or watcher, so the Power App checkout stays as the fallback. `web/help.html` staff help page.
- **Watcher:** binds `127.0.0.1`, falls back to `localhost` when Windows refuses 127.0.0.1 to a standard user;
  refuses non-loopback clients; token and origin checks; remembers a typed e-mail when the directory has none.
  The launcher saves the bound host in `watcher.json` and bypasses any proxy for its checks.
- **Schedule tools:** `scripts/data/New-ScheduleFromPage.ps1` builds `data/schedule.json` from the page (session
  keys identical to the master schedule workbook; overrides CSV for seats held, closed sessions and Teams links;
  `-Republish`), and `scripts/data/Update-WebFromParent.ps1` brings in a newer generated page.
- **Developer operations (ADR-004):** `scripts/common/DevCommon.ps1`; `Initialize-ShareLayout.ps1` (write/lock probe,
  clock offset, hardening advice), `Publish-ToShare.ps1` (staging, optional signing, archive, `publish.json` with
  SHA-256, variant guard, `-IncludeReadinessTool`), `Set-CodeSignature.ps1`, `New-StaffShortcut.ps1`,
  `Get-SchedulerHealth.ps1` (`-Fix`), `Invoke-DailyMaintenance.ps1` (on- and off-share backups, retention),
  `Export-RegistrationsToCsv.ps1` (workbook-aligned columns), `Start-IngestLoop.ps1`, `Test-WorkstationReadiness.ps1`,
  `Get-ReadinessSummary.ps1` and `Invoke-ShareStressTest.ps1` (multi-PC, five invariants).
- **Tests:** `tests/Invoke-SelfTests.ps1`, a dependency-free runner (56 cases: seat model, tracker, locks, both
  writers, multi-process concurrency, the watcher over HTTP, developer scripts on a temporary share) and
  `tests/Test-WindowsPowerShellCompat.ps1` (static 5.1 check: syntax, parameters, encodings, headers, JSON).
  Parent workflow `.github/workflows/standalone-selfscheduler-tests.yml` runs them on `windows-latest` under 5.1 and 7.
- **Docs:** ADR-002 (seat model), ADR-003 (page bridge), ADR-004 (operational security), runbooks (deploy and operate;
  pilot and A/B test plan), data-format and API reference, staff quick start; VS Code tasks.

### Changed
- Watcher, launcher, admin script, shared library and web files are byte-identical in both variants (enforced by
  tests); configs are per variant. Option B `softLock.timeoutSeconds` is 90.
- Developer scripts load the repo's code, never code from the share.
- ADR-001, master plan, feasibility/security and open questions revised and renamed to the `v0.3.0_` prefix;
  README and AGENTS rewritten; `config/devSettings.template.json` gains `variant`.
- Lint workflow for the future standalone repository runs the self-tests on Windows PowerShell 5.1 and 7.

### Fixed
- PowerShell 7 turned ISO timestamps in JSON into local `DateTime` values (culture-formatted text in the ledger,
  status files and exports): `ConvertFrom-JsonText` / `ConvertTo-IsoText` keep them as ISO text.
- Several array-return pitfalls in publish and maintenance; quadratic ledger export; CSV exports now UTF-8 with BOM.

### Removed
- `data/users/<email>.json` per-user files, `sessions.sample.json` and the Pester test file
  (`tests/SchedulerCommon.Tests.ps1`), replaced by the ledger, `New-ScheduleFromPage.ps1` and the self-test runner.

## [0.2.0] - 2026-12-16

### Added
- Two variants side by side (owner decision): `src/variants/optionB_softLock` (soft-lock direct write: ticket queue,
  atomic `write.lock`, stale recovery) and `src/variants/optionAC_inboxIngest` (inbox + single-writer ingest).
- 30-process concurrency test for option B: 18 Confirmed, 12 Waitlisted, no overbooking, no leftover locks.

## [0.1.1] - 2026-12-16

### Fixed
- Corrected the premise: all employees have read **and** write on the share (v0.1.0 assumed read-only). ADR-001,
  research and open questions rewritten; write model reopened.

## [0.1.0] - 2026-12-16

### Added
- Scaffold: launcher, loopback watcher, single-writer ingest with ledger-counted seats, developer deploy, maintenance
  and reporting scripts, docs (plan, research, ADR-001), agent instructions and VS Code workspace, frozen reference
  copies of parent v1.8.43 files. Parent live files unchanged.

# 578 EHRM Training App (Station 578)

[![Release](https://img.shields.io/badge/release-v1.3.8-blue)](CHANGELOG.md)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue)](https://opensource.org/licenses/Apache-2.0)
[![GitHub Pages](https://img.shields.io/badge/Deployment%20Ready-Live%20Demo-blue)](https://software-578-ehrm-trainingschedulerapp.pages.va.ghe.com/)

> 🌐 **Project overview page (executive summary, KPIs, architecture, import guide):** [docs/index.html](docs/index.html) — published via GitHub Pages at <https://kcoderva.github.io/578-EHRM-TrainingBookingApp/>


This repository contains the **unpacked (source-controlled)** Microsoft Power Platform assets, documentation, and ALM helpers for the 578 EHRM Training App used at Edward Hines Jr. VA Hospital (Station #578), VISN12.

## Contents

- [Current versions](#current-versions)
- [Repository layout](#repository-layout)
- [Quick start (maintainers)](#quick-start-maintainers)
- [Documentation](#documentation)
- [Public repo hygiene (important)](#public-repo-hygiene-important)
- [Credits / provenance (baseline)](#credits--provenance-baseline)
- [Contributing](#contributing)
- [License](#license)

> **Architecture at a glance:** a Power Apps **Canvas app** (`src/powerApps/`) is the user-facing front end;
> it reads/writes **SharePoint** lists (`src/sharePoint/`), companion **Power Automate** flows
> (`src/powerAutomate/`) handle provisioning, class-confirmation and 1-week-prior student reminders, backups, and TMS report ingestion, while **Power BI** (`src/analytics/`) provides
> reporting. The Power Platform **Solution** manifest (`src/solution.xml`) tracks packaged components;
> the legacy-exported flows (for example the TMS flow and the Student 1-Week Reminder flow) require a solution-aware re-export before managed-solution deployment.

![578 EHRM Training App banner](assets\images\logos\23715-Hines-Site-Theme-DASH-cheetah_14x9-SCREEN.png)

## Current versions

- **Project release (repo)**: v1.3.8 (2026-11-13) — developer-tooling maintenance release: `src/scripts/` reorganized into a language-first layout, several developer scripts repaired (the tool-shim restore no longer overwrites your PowerShell profile, backups no longer re-zip earlier backups, the `pre-commit` hook no longer blocks its own source, and scripts no longer depend on the current folder), and the canvas-app filter helper imported; no Canvas app, flow, SharePoint, or solution changes. Previous: v1.3.7 (2026-11-12) — Power Automate release adding the **Student 1-Week Reminder** flow (daily 7:00 a.m. Central email + Teams card for classes starting within 7 days; ships in test mode) and the browser-based **Super User Registration dashboard** — see [CHANGELOG.md](CHANGELOG.md)
- **Canvas app (component)**: v1.3.5 (*unchanged in v1.3.8*) — v1.1.20 → v1.3.5; documented in [src/powerApps/README.md](src/powerApps/README.md) and the `v1.3.5_*` analysis docs ([diff](src/powerApps/v1.3.5_diffAnalysis.md), [summary](src/powerApps/v1.3.5_changeSummary.md), [known issues](src/powerApps/v1.3.5_knownIssues.md), [roadmap](src/powerApps/v1.3.5_recommendations.md)).
- **Power Automate (component)** (*unchanged in v1.3.8*): five flows — `AppUserList`, `SendReminders` (class-confirmation flow v0.2.0 **plus the Student 1-Week Reminder flow v1.4.0**, added in v1.3.7 and still in test mode), `CreateBackups`, and `parseTMSReportsToSharePoint` (v1.0.0; v1.3.0 / v1.3.6 development snapshots are included but unreleased) — see [src/powerAutomate/README.md](src/powerAutomate/README.md) and [src/powerAutomate/SendReminders/README.md](src/powerAutomate/SendReminders/README.md)
- **SharePoint** (*unchanged in v1.3.8*): app lists + national EHRM **Sandbox Resource Center** reference lists/library — *the app uses a `MasterScheduleList.scenarioDescription_multitext` column (plus the existing `sessionActive_text` flag); the SharePoint list-schema extraction under `src/sharePoint/` is deferred to a future patch* — see [src/sharePoint/README.md](src/sharePoint/README.md)
- **Analytics** (*unchanged in v1.3.8*): Power BI `Signup Tool` + `SuperUserDashboard-Final` (WIP) + TMS reporting, including the internal `578 EHRM Training Details Reports.pbix` fed by the flow-managed SharePoint CSV — see [src/analytics/README.md](src/analytics/README.md)
- **Scripts & tools** (*reorganized in v1.3.8*): tracked tools under `src/scripts/pwsh/{devEnvironment,gitHooks,powerPlatform,repoMaintenance}/` (dev-environment check and tool shims, git hook sources, Power Apps web helper and canvas-app filter, workspace backup) plus git-ignored `local/` tooling for Python analytics, SharePoint exports, and canvas-diff analysis, and the standalone **Super User Registration dashboard** (`src/scripts/html/superUserRegistrationDashboard.html` — drop in two SharePoint CSV exports, get registered / not-registered Super Users and ready-to-send reminder emails) — see [src/scripts/README.md](src/scripts/README.md)

## Repository layout

- [src/](src/) — unpacked, human-reviewable source artifacts
  - Canvas app: [src/powerApps/](src/powerApps/) (unpacked source under `.unpacked/`; newer `pac` emits `layoutDefault/` + `layoutSourceCode/`)
  - Power Automate: [src/powerAutomate/](src/powerAutomate/)
  - SharePoint lists/search config: [src/sharePoint/](src/sharePoint/)
  - Analytics (Power BI, SQL & TMS): [src/analytics/](src/analytics/)
  - Scripts, hooks & tools (incl. the Super User Registration dashboard): [src/scripts/](src/scripts/)
- `config/` — architecture notes, runbooks, environment templates, and tooling helpers *(git-ignored as of v0.3.6; local-only)*
- [docs/](docs/) — public project docs (status, release notes, security, contributors)
- [assets/](assets/) — images/branding used by docs

Local-only (git-ignored): `dist/`, `tmp/`, `archive/`, `config/`, any folder named `local/` (for example `docs/local/` and the private tooling under `src/scripts/pwsh/local/`, `src/scripts/python/local/`, and `src/scripts/node/local/`), and developer planning documents such as `src/scripts/*_enhancementActionPlan.md`. Data files (`.csv`, `.xlsx`, etc.) and compressed archives (`.7z`, `.gz`, etc.) are also broadly git-ignored — see [`.gitignore`](.gitignore).

## Quick start (maintainers)

Prerequisites:
- Power Platform CLI (`pac`)
- Access to the target Power Platform environment (to export Solution / Canvas app)
- VS Code (optional, but recommended — tasks are preconfigured)
- Windows: `git config --global core.longpaths true` (some flow-export paths run to about 200 characters from the repository root, so clone into a short folder or enable long paths)

Typical loop:
1. Export artifacts to `dist/release/` (local-only).
2. Unpack to source:
   - Canvas app → `src/powerApps/.unpacked/`
   - Solution zip → `config/solutions/EHRMTrainingBooking/` *(local-only; git-ignored as of v0.3.6)*
3. Review diffs and sanitize environment-specific values.
4. Update docs (README/changelog/release drafts).
5. Commit and tag the release.

VS Code tasks are defined in [.vscode/tasks.json](.vscode/tasks.json).

## Documentation

- Project overview (leadership + developer landing page, GitHub Pages): [docs/index.html](docs/index.html)
- Project status / release readiness: [docs/PROJECT_STATUS.md](docs/PROJECT_STATUS.md)
- Power Automate flows (all five, including the Student 1-Week Reminder flow): [src/powerAutomate/README.md](src/powerAutomate/README.md)
- Scripts, hooks & the Super User Registration dashboard: [src/scripts/README.md](src/scripts/README.md)
- Architecture overview: `config/architecture/ARCHITECTURE.md` *(local-only; git-ignored as of v0.3.6)*
- ALM runbook: `config/runbooks/ALM-RUNBOOK.md` *(local-only; git-ignored as of v0.3.6)*
- Release drafts and templates: [docs/release-notes/](docs/release-notes/)
- Security policy: [.github/SECURITY.md](.github/SECURITY.md)
- Contributors / provenance: [docs/CONTRIBUTORS.md](docs/CONTRIBUTORS.md)

## Public repo hygiene (important)

Unpacked Power Platform artifacts frequently contain environment-specific identifiers and org/internal values:

- tenant IDs, environment IDs
- SharePoint site URLs
- connector connection references
- email addresses and display names

Before publishing changes broadly, review/sanitize unpacked sources under `src/` and keep secrets/PII out of Git.
See the security policy: [.github/SECURITY.md](.github/SECURITY.md).

## Credits / provenance (baseline)

This project started from template artifacts that will be heavily modified:

- Canvas Power App baseline `.msapp` and sanitized SharePoint list samples were provided by a VA Health Informatics contributor (credited in [docs/CONTRIBUTORS.md](docs/CONTRIBUTORS.md)).
- The initial `AppUserList` Power Automate flow template was authored by the repository maintainer and adapted here as the first baseline flow.

## Contributing

- Guidelines: [.github/CONTRIBUTING.md](.github/CONTRIBUTING.md)
- Code owners: [.github/CODEOWNERS](.github/CODEOWNERS)

## License

Licensed under the Apache License, Version 2.0 — see [LICENSE](LICENSE). All source files carry the Apache 2.0 header (`Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)`).

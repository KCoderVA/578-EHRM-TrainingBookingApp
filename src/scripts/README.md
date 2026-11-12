<!--
Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
-->

# Scripts & Developer Tools

Repository tooling for the 578 EHRM Training App: **git hooks**, **PowerShell developer helpers**, and a
standalone **browser dashboard** for Super User registration follow-up. None of this is part of the deployed
Power Platform solution — it supports the maintainers and analysts working in this repository.

**Status @ v1.3.7:** the dashboard (`exec-dashboard-v4.html`) and this README are new in v1.3.7. The git hooks
were re-enabled in v1.1.20; the PowerShell helpers are unchanged.

## Contents

| Path | Kind | What it does |
|---|---|---|
| [`exec-dashboard-v4.html`](exec-dashboard-v4.html) | Browser dashboard | Compares the *Desk Reservations* and *SuperUserList* CSV exports to show which Super Users have registered, and builds reminder e-mails. |
| [`hooks/pre-commit.ps1`](hooks/pre-commit.ps1) | Git hook source | Blocks commits that stage `dist/` build artifacts or true secrets; warns about environment values. |
| [`hooks/pre-push.ps1`](hooks/pre-push.ps1) | Git hook source | Warns when `VERSION`, the newest `CHANGELOG.md` entry, or tracked `dist/` files look inconsistent. |
| [`pwsh/Ensure-DevProfile.ps1`](pwsh/Ensure-DevProfile.ps1) | PowerShell helper | Loads your PowerShell profile, then runs the tool-shim restore script. |
| [`pwsh/Restore-CustomToolShims.ps1`](pwsh/Restore-CustomToolShims.ps1) | PowerShell helper | Rewrites the PowerShell profile with shims for user-scope tool installs. |
| [`pwsh/backupProject.ps1`](pwsh/backupProject.ps1) | PowerShell helper | Zips the whole project folder into `archive/backup/` and integrity-tests the zip. |
| [`pwsh/powerapps-web.ps1`](pwsh/powerapps-web.ps1) | PowerShell helper | Packages, opens, and checks the unpacked Canvas app source for the web-based workflow. |
| `local/`, `pwsh/local/`, `.py/` | Local-only | Git-ignored scratch folders; not published and not documented here. |

## Super User Registration dashboard

[`exec-dashboard-v4.html`](exec-dashboard-v4.html) is a single self-contained web page (no server, install, or
Power BI needed) that answers *"which Super Users have not registered for a class yet?"* from two SharePoint
exports.

### Use

1. Export the **Desk Reservations** and **SuperUserList** SharePoint lists to CSV.
2. Open `exec-dashboard-v4.html` in a browser.
3. Drop each CSV into its box. The standard columns are detected automatically; if your export uses different
   headers, a mapping menu appears (registration e-mail; Super User e-mail, first name, last name, service,
   role, team, and sandbox access).
4. Select **Calculate Dashboard**. Load fresh exports and recalculate whenever the data changes.

### What it shows

- KPI tiles: total unique Super Users, registered, not yet registered, and total class seats booked.
- Registered and not-registered breakdowns by service (top 12), Super User role (top 12), and team, plus the
  sandbox readiness of non-registrants.
- A searchable contact list of non-registrants with a **Reminder Email** link per person, an **Email ALL
  Non-Registrants** link (one message with everyone on the BCC line), and **Copy All Emails** / per-service
  **Copy emails** buttons.

Registrations are matched to the roster on e-mail address (case-insensitive). People are de-duplicated, and
anyone registered for several classes is counted once.

### Privacy and requirements

- The CSVs are parsed locally in the browser; the page does not upload or store anything. The exports contain
  staff names and e-mail addresses, so keep them out of the repository.
- The only external request is the PapaParse 5.4.1 script from `cdnjs.cloudflare.com` (the `<script src>` near
  the top of the file), so the page needs internet access to that CDN. To run it offline, save
  `papaparse.min.js` locally and point that `<script src>` at the local copy.
- A `mailto:` link with a long BCC list can exceed what some mail clients accept. If the message does not
  open, use **Copy All Emails** and paste the addresses instead.

## Git hooks

[`hooks/pre-commit.ps1`](hooks/pre-commit.ps1) and [`hooks/pre-push.ps1`](hooks/pre-push.ps1) are the
repository's validation hooks. They are **tracked source only**: Git does not install hooks from the working
tree and runs only extension-less hook files, so a fresh clone has **no hooks active** until you install them
(see below).

### Behavior

| Hook | Blocks (exit 1) | Warns only |
|---|---|---|
| `pre-commit` | Staged files under `dist/`; private keys, password and connection-string `pwd` assignments, GitHub tokens (`ghp_…`, `github_pat_…`), AWS access key IDs, bearer tokens | GUIDs, `*.sharepoint.com` URLs, and `@va.gov` e-mail addresses (expected in unpacked Power Apps source) |
| `pre-push` | Nothing by default | `VERSION` is not `MAJOR.MINOR.PATCH`; the newest `## [x.y.z]` entry in `CHANGELOG.md` differs from `VERSION`; files under `dist/` are tracked |

Set `$StrictMode = $true` at the top of either script to make its warnings blocking. `pre-commit` does not scan
binary-type files (`.msapp`, `.msapr`, `.zip`, `.pbix`, `.pbit`, images, `.pdf`, `.xlsx`, `.xls`).

### Install (optional, per clone)

Create two extension-less wrapper files in `.git/hooks/`. Git for Windows runs them with its bundled `sh`;
PowerShell 7 (`pwsh`) must be on `PATH`.

`.git/hooks/pre-commit`

```sh
#!/bin/sh
exec pwsh -NoProfile -File "$(git rev-parse --show-toplevel)/src/scripts/hooks/pre-commit.ps1"
```

`.git/hooks/pre-push`

```sh
#!/bin/sh
exec pwsh -NoProfile -File "$(git rev-parse --show-toplevel)/src/scripts/hooks/pre-push.ps1"
```

Tested with Git for Windows and PowerShell 7: a staged `dist/` file or private-key marker blocks the commit, a
clean commit passes, and a `VERSION` / `CHANGELOG.md` mismatch only prints a warning on push. If your
PowerShell execution policy blocks the scripts, add `-ExecutionPolicy Bypass` to the `pwsh` command. Skip a hook
for a single command with `git commit --no-verify` or `git push --no-verify`.

### Known quirks

- **`pre-commit` trips on its own source.** A comment in `pre-commit.ps1` ends a line with `pwd=`, and the scan
  matches across line breaks, so the script matches its own connection-string rule. With the hook installed,
  commit changes to that file with `git commit --no-verify` (or reword the comment).
- The hard-block patterns are intentionally broad. Documentation that spells out a password or `pwd`
  assignment will be blocked too; describe such examples in words instead.

## PowerShell helpers

Run these from the repository root in PowerShell 7. The backup and profile scripts locate the repository from
their own path; `powerapps-web.ps1` uses `./src/...` paths relative to the current directory.

### `pwsh/powerapps-web.ps1 -Action <name>`

Helper for the web-based Power Apps workflow (no Power Apps Studio desktop client):

| Action | What it does |
|---|---|
| `status` | Reports whether `./src/powerApps/.unpacked/layoutDefault/` (with a count of its `*.fx.yaml` files), the `./src/powerApps/.msapp` folder, and the `pac` CLI are available. |
| `package` | Runs `pac canvas pack` on `./src/powerApps/.unpacked/layoutDefault`, writes `./dist/release/578EHRMTrainingApp.msapp` (`dist/` is git-ignored), and prints the import steps. |
| `open-portal` | Opens `https://make.powerapps.com` (hard-coded in the script) with a short web-workflow reminder. |
| `open-source` | Opens `./src/powerApps/.unpacked/layoutDefault` in VS Code (`code`). |
| `help` (default) | Lists the actions. |

See [`../powerApps/README.md`](../powerApps/README.md) for the Canvas app itself.

### `pwsh/backupProject.ps1`

Zips the **entire project folder** (the repository root, found from the script's own location) with
`Compress-Archive` to a temporary file, tests it with `7z t`, moves it to `archive/backup/` as
`yyyy.MM.dd-HH.mm.ss_GHEC-US-Repo.zip`, tests it again, and prints a SUCCESS or FAILED summary. It pauses for 15
seconds after printing the paths so you can cancel, and it needs `7z` (7-Zip) available in the session (on
`PATH` or through the profile shim below). Because it zips everything, including git-ignored local content such
as `archive/`, treat the backups as local-only: never share or commit them.

### `pwsh/Ensure-DevProfile.ps1` and `pwsh/Restore-CustomToolShims.ps1`

For machines where tools must be installed in user scope (VA IT policy) and are therefore not on the default
`PATH`.

- `Ensure-DevProfile.ps1` dot-sources your PowerShell profile (with a warning if it does not exist), then runs
  `Restore-CustomToolShims.ps1`.
- `Restore-CustomToolShims.ps1` checks for `dotnet`, 7-Zip, Node.js, and Docker under `%USERPROFILE%`, saves a
  timestamped copy of the current-user/current-host profile (`<profile>.backup_<yyyyMMdd_HHmmss>`), and then
  **overwrites** that profile with a fixed block: the WinGet *CommandNotFound* module import plus shim functions
  for `dotnet`, `7z`, `node`, `npm`, `npx`, and `docker`. (The GitHub CLI check and shim are commented out in
  the script.) It ends with an Enter prompt; open a new terminal afterwards. Anything else in your profile is
  replaced, so merge it back from the backup if you need it.

## VS Code tasks

[`.vscode/tasks.json`](../../.vscode/tasks.json) wires these helpers into the workspace: **Setup: Ensure dev
profile & tool shims** (`Ensure-DevProfile.ps1`, configured with `runOn: worktreeCreated`) and **Power Apps:
Status overview** (`powerapps-web.ps1 -Action status`), alongside the `pac` canvas pack/unpack and solution
export/unpack tasks.

## Component history

| Version | Change |
|---|---|
| v1.3.7 | Added the Super User Registration dashboard (`exec-dashboard-v4.html`) and this README. |
| v1.1.20 | Re-enabled the `pre-commit` and `pre-push` hook scripts (previously disabled stubs). |

## See also

- [Repository README](../../README.md) and [CHANGELOG](../../CHANGELOG.md)
- [Analytics README](../analytics/README.md) — Power BI, SQL, and the dashboard's place beside them
- [Security policy](../../.github/SECURITY.md) — vulnerability reporting and best practices

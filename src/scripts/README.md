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

Repository tooling for the 578 EHRM Training App: **developer-environment checks**, **Power Platform
helpers**, **git hook sources**, a **workspace backup**, and a standalone **browser dashboard** for Super
User registration follow-up — plus a set of **local-only** (git-ignored) analysis and export tools that live
only in the maintainer's workspace. None of this is part of the deployed Power Platform solution; it supports
the maintainers and analysts who work in this repository.

**Status @ v1.3.8 (2026-11-13):** the folder was reorganized into language-first / purpose-second
subfolders, every script was reviewed and updated for the current repository layout (paths, headers, help,
bugs), and duplicate and superseded versions were retired to the archive. A local-only enhancement action plan
guides the next round of tooling work (see [Enhancement action plan](#enhancement-action-plan-local-only)).
See [Component history](#component-history) for the full list of changes.

## Folder layout

```text
src/scripts/
├── README.md                                  this file
├── v1.3.8_enhancementActionPlan.md            ── git-ignored: local-only developer planning document ──
├── html/
│   └── superUserRegistrationDashboard.html    Super User registration dashboard (was exec-dashboard-v4.html)
├── pwsh/
│   ├── devEnvironment/
│   │   ├── Ensure-DevProfile.ps1              session tool check (+ opt-in shim refresh); VS Code worktree task
│   │   └── Restore-CustomToolShims.ps1        non-destructive "managed block" tool shims in your profile
│   ├── gitHooks/
│   │   ├── pre-commit.ps1                     blocks dist/ artifacts and secrets (hook SOURCE, not installed)
│   │   └── pre-push.ps1                       warns on VERSION / CHANGELOG / dist inconsistencies
│   ├── powerPlatform/
│   │   ├── CLI-FilterCanvasApps.ps1           every column of every canvas app you can see, filterable
│   │   ├── CLI-UnpackCanvasLayouts.ps1        .msapp -> every pac layout, with the PA3999 modernDataGrid workaround
│   │   └── powerapps-web.ps1                  status / pack / open helpers for the web-based Canvas workflow
│   ├── repoMaintenance/
│   │   ├── backupProject.ps1                  integrity-tested zip of the whole workspace -> archive/backup/
│   │   └── Convert-ChangelogToPowerFxHtml.ps1 CHANGELOG.md -> Power Fx HtmlText for the app's Help screen
│   └── local/                                 ── git-ignored: maintainer workspace only ──
│       ├── canvasDiff/                        5-stage Canvas source diff pipeline + shared helper
│       ├── devEnvironment/                    Backup-VSCodeToOneDrive.ps1 (machine-level VS Code backup/restore)
│       ├── powerPlatform/                     createArchivalApp.ps1 (Desktop scaffold + versioned app archive)
│       └── sharePoint/                        exportSuperUserListData.ps1, sharePointListWebRequest.ps1
├── python/
│   ├── learningLabExplorer/
│   │   ├── buildLearningLabExplorer.py        builds docs/index.html (Learning Lab class registration page)
│   │   ├── buildMasterScheduleWorkbook.py     builds the redesigned master schedule .xlsx (sessions, seat counts, registrations)
│   │   └── data/                              v*_roleTopics.csv, v*_roleTaxonomy.csv (role picker areas), v*_explorerRoleSessions.csv
│   ├── userGuide/
│   │   └── buildRegistrationGuide.py          builds docs/userGuides/ (registration user guide + app Help text)
│   └── local/                                 ── git-ignored ──
│       ├── canvasDiff/                        v1.1.20_* inventory / churn / screen-diff / App Checker tools
│       ├── csvToDashboard/                    csv_to_dashboard.py (any CSV -> interactive HTML dashboard)
│       └── tmsAnalytics/                      tmsEhrmDailySummary.py (TMS export -> Power BI daily trend CSV)
└── node/
    └── local/                                 ── git-ignored ──
        └── installPowerPlatformSkills.js      vendored Microsoft power-platform-skills installer
```

## Conventions

- **Language first, purpose second.** PowerShell lives under `pwsh/`, Python under `python/`, Node under
  `node/`, browser tools under `html/`; inside each, folders are named for what the tools do
  (`devEnvironment`, `gitHooks`, `powerPlatform`, `repoMaintenance`, `sharePoint`, `canvasDiff`, …).
- **`local/` means private.** Any folder named `local` is git-ignored by the repository-wide rule in
  [`.gitignore`](../../.gitignore) (section 3), so everything under `pwsh/local/`, `python/local/` and
  `node/local/` stays in the maintainer's workspace and never reaches the public mirror. Put new scripts that
  contain internal URLs, IDs, personal paths, or data handling in a `local/` subfolder. (The pre-v1.3.8
  `src/scripts/.py/` path also stays ignored as a safety net, and developer planning documents named
  `src/scripts/*_enhancementActionPlan.md` are ignored by their own rule.)
- **Stable names for tracked tools.** Tracked scripts keep stable, unprefixed file names because VS Code
  tasks, documentation, and skills reference them by path. Their component version lives in this README
  ([Component history](#component-history)) and in each script's `.NOTES`. Local files that already carry a
  version prefix (for example `v1.1.20_*.py`) keep it while their content is unchanged.
- **Location independent.** Every script finds the repository root by walking up from its own folder to the
  first folder that contains both `VERSION` and `.git`, so scripts run from any current directory and keep
  working if they are moved again.
- **Headers and help.** Every script starts with the Apache 2.0 license header; PowerShell scripts carry
  comment-based help, so `Get-Help <script> -Full` documents parameters and examples.
- **Encoding.** `.ps1` files use CRLF, `.md`/`.py` use LF (per [`.gitattributes`](../../.gitattributes)),
  all UTF-8. Scripts that also run on Windows PowerShell 5.1 are kept ASCII-only, and local scripts that
  contain non-ASCII characters are saved with a UTF-8 BOM — Windows PowerShell 5.1 reads BOM-less files as
  ANSI, where an em-dash decodes to a "smart quote" that breaks parsing.
- **PowerShell 7** unless a script says otherwise (`#Requires` at the top of each file).
- **Archive before change.** Pre-change copies go to `archive/src/scripts/` (git-ignored; see
  [Archive of the v1.3.8 reorganization](#archive-of-the-v138-reorganization)).

## Tracked tools (published)

| Path | Kind | What it does |
|---|---|---|
| [`html/superUserRegistrationDashboard.html`](html/superUserRegistrationDashboard.html) | Browser dashboard | Compares the *Desk Reservations* and *SuperUserList* CSV exports to show which Super Users have registered, and builds reminder e-mails. |
| [`pwsh/devEnvironment/Ensure-DevProfile.ps1`](pwsh/devEnvironment/Ensure-DevProfile.ps1) | Session check | Reports whether the tools the scripts need resolve; loads your profile when dot-sourced into a `-NoProfile` session; `-RestoreShims` is opt-in. Never prompts or pauses. |
| [`pwsh/devEnvironment/Restore-CustomToolShims.ps1`](pwsh/devEnvironment/Restore-CustomToolShims.ps1) | Profile helper | Adds alias shims for user-scope tools that are installed but not resolvable, inside a delimited managed block; never touches the rest of the profile. |
| [`pwsh/gitHooks/pre-commit.ps1`](pwsh/gitHooks/pre-commit.ps1) | Git hook source | Blocks commits that stage `dist/` build artifacts or true secrets; warns about environment values. |
| [`pwsh/gitHooks/pre-push.ps1`](pwsh/gitHooks/pre-push.ps1) | Git hook source | Warns when `VERSION`, the newest `CHANGELOG.md` release entry, or tracked `dist/` files look inconsistent. |
| [`pwsh/powerPlatform/CLI-FilterCanvasApps.ps1`](pwsh/powerPlatform/CLI-FilterCanvasApps.ps1) | Power Platform query | Lists canvas apps with ~140 columns from the Power Platform API (owner, App ID, commit message, permissions, connectors, …), filtered on any column. |
| [`pwsh/powerPlatform/CLI-UnpackCanvasLayouts.ps1`](pwsh/powerPlatform/CLI-UnpackCanvasLayouts.ps1) | Power Platform helper | Unpacks the newest `.msapp` into `src/powerApps/.unpacked/layout{SourceCode,Default,Experimental}`; when the classic layouts fail with `PA3999 modernDataGrid` it unpacks a patched temporary copy instead (reference only — never pack it). |
| [`pwsh/powerPlatform/powerapps-web.ps1`](pwsh/powerPlatform/powerapps-web.ps1) | Power Platform helper | Status, `pac canvas pack`, and open-portal / open-source shortcuts for the web-based Canvas workflow. |
| [`pwsh/repoMaintenance/backupProject.ps1`](pwsh/repoMaintenance/backupProject.ps1) | Backup | Zips the whole workspace (except earlier backups) into `archive/backup/` and integrity-tests the zip. |
| [`pwsh/repoMaintenance/Convert-ChangelogToPowerFxHtml.ps1`](pwsh/repoMaintenance/Convert-ChangelogToPowerFxHtml.ps1) | Docs → app | Converts `CHANGELOG.md` into the Power Fx `HtmlText` formula for the canvas app's Help screen release notes. |
| [`python/learningLabExplorer/buildLearningLabExplorer.py`](python/learningLabExplorer/buildLearningLabExplorer.py) | Page generator | Builds the GitHub Pages class registration page (`docs/index.html`) from the schedule CSV exports. Standard library only. |
| [`python/userGuide/buildRegistrationGuide.py`](python/userGuide/buildRegistrationGuide.py) | Guide generator | Builds the Learning Lab registration user guide (`docs/userGuides/`: markdown, Pages HTML, resized screenshots) and the Power Fx text for the app's Help screen tutorial. Needs Pillow. |

### Learning Lab class registration page generator

[`python/learningLabExplorer/buildLearningLabExplorer.py`](python/learningLabExplorer/buildLearningLabExplorer.py) (v1.8.7) writes
[`docs/index.html`](../../docs/index.html), the self-contained page where employees pick their role, browse classes,
collect up to 6 sessions, and open the Training canvas app with those sessions in the URL. The page template is embedded
in the script, so **edit the script and rerun it — never edit `docs/index.html` by hand**. The current page is
**Explorer v8** (shopping-style *My Class List*, *Proceed to Checkout* that clears the list, *My Active Classes* link,
CST/CDT times, virtual Microsoft Teams classes for building 888/999 with the optional `VirtualEvent_TeamsLink_url` link,
and a fresh start on every visit: nothing is saved in the browser, and old `llRegistration_*` keys are deleted on load).
**Explorer v9** (unreleased) adds a **two-step role picker**. Step 1: pick an area (Nursing, Scheduling, Physicians, ...)
or search every role by name and keyword. Step 2: the area's roles, grouped by specialty or job family, with *Most common*
roles first, a one-line "pick this if", "Same classes as" hints, and rare one-off roles in a final *Specialized roles*
section. The areas come from [`data/v*_roleTopics.csv`](python/learningLabExplorer/data/) and each role's area, specialty,
keywords and consolidation notes from `data/v*_roleTaxonomy.csv` (newest version prefix wins). This is navigation only:
the official role names, sessions, seats and role-to-class data are unchanged, so the Training App deep link still matches.

```powershell
# Rebuild from the page itself (no schedule CSVs needed), e.g. after editing the taxonomy CSVs
python src\scripts\python\learningLabExplorer\buildLearningLabExplorer.py --from-html docs\index.html
# Refresh the computed taxonomy columns (session/class counts, identical class lists) and add rows for new roles
python src\scripts\python\learningLabExplorer\buildLearningLabExplorer.py --from-html docs\index.html --update-taxonomy
# Write the one-row-per-role-per-session extract with the taxonomy columns
python src\scripts\python\learningLabExplorer\buildLearningLabExplorer.py --from-html docs\index.html --export-sessions
```

```powershell
python src\scripts\python\learningLabExplorer\buildLearningLabExplorer.py
python src\scripts\python\learningLabExplorer\buildLearningLabExplorer.py --schedule <User_MasterScheduleList.csv> --copy-to <extra copy.html>
```

Inputs (defaults in the script): the role-by-session schedule export (`src/sharePoint/list/users_MasterScheduleList/`),
plus the local-only MasterScheduleList and national EHRM Scenario exports for class descriptions. The script prints
the classes that still have no description. Page images are embedded from
[`assets/images/learningLabExplorer/`](../../assets/images/learningLabExplorer/) (override with `--images`): web-sized copies of
`assets/images/logos/banner_HinesVA.png`, `23715-Hines-Site-Theme-DASH-cheetah_14x9-SCREEN.png`, the seal cropped from the banner,
and `Hines Analytics Logo/SVG/...-IM-07.svg`. Replace a file with the same name to change an image.

### Master schedule workbook generator

[`python/learningLabExplorer/buildMasterScheduleWorkbook.py`](python/learningLabExplorer/buildMasterScheduleWorkbook.py) (unreleased)
writes `src/sharePoint/list/users_MasterScheduleList/v<VERSION>_userMasterScheduleListRedesign.xlsx`: the
User_MasterScheduleList rows with the role picker's topic columns, a Teams link placeholder, the registered students'
e-mails, and seat counts that are **counted** from a registrations log instead of being added and subtracted on every
role row. Sheets: `README` (the design), `Sessions` (one row per class session, owns the seats), `SessionRoles` (the
original list, one row per role per session), `Registrations`, `Roles`, `Topics` and `ColumnGuide`. Needs `openpyxl`
(`pip install openpyxl`).

```powershell
python src\scripts\python\learningLabExplorer\buildMasterScheduleWorkbook.py
python src\scripts\python\learningLabExplorer\buildMasterScheduleWorkbook.py --schedule <User_MasterScheduleList.csv>
```

Without `--schedule` the rows are rebuilt from `docs/index.html`, so columns the page does not hold (original row
numbers, student/change-consultant columns) are blank or rebuilt. With `--schedule` every column of the export is kept and
the file goes to the git-ignored `local/` subfolder, because the export may hold student e-mails.

### Learning Lab registration user guide generator

[`python/userGuide/buildRegistrationGuide.py`](python/userGuide/buildRegistrationGuide.py) (unreleased, next release
v1.8.34) holds the step-by-step text of the registration guide **once** and writes every copy of it:

- `docs/userGuides/v<GUIDE_VERSION>_learningLabRegistrationGuide.md` — the repo guide;
- `docs/userGuides/index.html` — the GitHub Pages guide (`/userGuides/`);
- `docs/userGuides/images/` — web-sized copies of the screenshots in
  [`assets/images/screenshots/v1.8.33_registrationGuide/`](../../assets/images/screenshots/v1.8.33_registrationGuide/);
- `tmp/userGuide/helpStepsItems.txt` and `helpBodyHtmlText.txt` (git-ignored) — Power Fx for the Help screen's
  `galHelpSteps.Items` and `htmlHelpBody.HtmlText` (14 pages: Welcome, 12 steps, Questions and help). The HTML uses
  single-quoted attributes only, as Power Fx strings require; the script checks this.

```powershell
& "$env:USERPROFILE\.venvs\578-ehrm-tms\Scripts\python.exe" src\scripts\python\userGuide\buildRegistrationGuide.py
```

Edit the step text in the script (never the generated files), rerun it, then paste or push the two Power Fx texts
into `ReleaseNotes`. The app loads the screenshots from `https://kcoderva.github.io/578-EHRM-TrainingBookingApp/userGuides/images/`,
so they appear only after the public mirror is pushed. Redact other people's names and e-mails in new screenshots first
(keep unredacted originals in the git-ignored `local/` folder).

### Super User Registration dashboard

[`html/superUserRegistrationDashboard.html`](html/superUserRegistrationDashboard.html) (first shipped in v1.3.7
as `exec-dashboard-v4.html`) is a single self-contained web page (no server, install, or Power BI needed) that
answers *"which Super Users have not registered for a class yet?"* from two SharePoint exports.

**Use**

1. Export the **Desk Reservations** and **SuperUserList** SharePoint lists to CSV — from SharePoint
   (*Export → CSV*) or with the local `pwsh/local/sharePoint/exportSuperUserListData.ps1`, which writes both
   files to `src/analytics/tms/lists/`.
2. Open `superUserRegistrationDashboard.html` in a browser.
3. Drop each CSV into its box. The standard columns are detected automatically; if your export uses different
   headers, a mapping menu appears (registration e-mail; Super User e-mail, first name, last name, service,
   role, team, and sandbox access).
4. Select **Calculate Dashboard**. Load fresh exports and recalculate whenever the data changes.

**What it shows**

- KPI tiles: total unique Super Users, registered, not yet registered, and total class seats booked.
- Registered and not-registered breakdowns by service (top 12), Super User role (top 12), and team, plus the
  sandbox readiness of non-registrants.
- A searchable contact list of non-registrants with a **Reminder Email** link per person, an **Email ALL
  Non-Registrants** link (one message with everyone on the BCC line), and **Copy All Emails** / per-service
  **Copy emails** buttons.

Registrations are matched to the roster on e-mail address (case-insensitive). People are de-duplicated, and
anyone registered for several classes is counted once.

**Privacy and requirements**

- The CSVs are parsed locally in the browser; the page does not upload or store anything. The exports contain
  staff names and e-mail addresses, so keep them out of the repository (`src/analytics/tms/` is fully
  git-ignored).
- The only external request is the PapaParse 5.4.1 script from `cdnjs.cloudflare.com` (the `<script src>` near
  the top of the file), so the page needs internet access to that CDN. To run it offline, save
  `papaparse.min.js` locally and point that `<script src>` at the local copy.
- A `mailto:` link with a long BCC list can exceed what some mail clients accept. If the message does not
  open, use **Copy All Emails** and paste the addresses instead.

### Git hooks

[`pwsh/gitHooks/pre-commit.ps1`](pwsh/gitHooks/pre-commit.ps1) and
[`pwsh/gitHooks/pre-push.ps1`](pwsh/gitHooks/pre-push.ps1) are the repository's validation hooks. They are
**tracked source only**: Git does not install hooks from the working tree and runs only extension-less hook
files, so a fresh clone has **no hooks active** until you install them (see below).

| Hook | Blocks (exit 1) | Warns only |
|---|---|---|
| `pre-commit` | Staged files under `dist/`; private keys, password and connection-string password assignments, GitHub tokens (`ghp_…`, `github_pat_…`), AWS access key IDs, bearer tokens | GUIDs, `*.sharepoint.com` URLs, and `@va.gov` e-mail addresses (expected in unpacked Power Apps source) |
| `pre-push` | Nothing by default | `VERSION` is not `MAJOR.MINOR.PATCH`; the newest `## [x.y.z]` entry in `CHANGELOG.md` differs from `VERSION`; files under `dist/` are tracked |

Set `$StrictMode = $true` at the top of either script to make its warnings blocking. `pre-commit` does not scan
binary-type files (`.msapp`, `.msapr`, `.zip`, `.pbix`, `.pbit`, images, `.pdf`, `.xlsx`, `.xls`). Between
releases `VERSION` is already bumped while the newest CHANGELOG release entry still names the previous
version, so the `pre-push` CHANGELOG warning is expected until the next release entry is written.

**Install (optional, per clone).** Create two extension-less wrapper files in `.git/hooks/`. Git for Windows
runs them with its bundled `sh`; PowerShell 7 (`pwsh`) must be on `PATH`.

`.git/hooks/pre-commit`

```sh
#!/bin/sh
exec pwsh -NoProfile -File "$(git rev-parse --show-toplevel)/src/scripts/pwsh/gitHooks/pre-commit.ps1"
```

`.git/hooks/pre-push`

```sh
#!/bin/sh
exec pwsh -NoProfile -File "$(git rev-parse --show-toplevel)/src/scripts/pwsh/gitHooks/pre-push.ps1"
```

If your PowerShell execution policy blocks the scripts, add `-ExecutionPolicy Bypass` to the `pwsh` command.
Skip a hook for a single command with `git commit --no-verify` or `git push --no-verify`. (Wrappers installed
before v1.3.8 point at the old `src/scripts/hooks/` path and must be updated.)

**Verified behavior (v1.3.8, throwaway repository):** a staged `dist/` file and a private-key marker each block
the commit (exit 1); a clean file passes; a GUID only prints the NOTE; `pre-push` in this repository prints the
expected CHANGELOG/VERSION warning and exits 0.

**Known quirk.** The hard-block patterns are intentionally broad: documentation that spells out a password or
connection-string password assignment will be blocked too, so describe such examples in words instead. (The
older quirk where `pre-commit.ps1` blocked commits of *its own source* — a comment ending in the very pattern it
scans for — was fixed in v1.3.8.)

### Dev environment

For machines where tools must be installed in user scope (VA IT policy) and are therefore not always on the
default `PATH`.

**`pwsh/devEnvironment/Ensure-DevProfile.ps1`** — safe to run any time; it is the command behind the VS Code
task **Setup: Ensure dev profile & tool shims**, which runs automatically when a worktree is created (including
agent sessions), so it never prompts, never pauses, and always exits 0.

```powershell
. .\src\scripts\pwsh\devEnvironment\Ensure-DevProfile.ps1          # dot-source: loads your profile into a -NoProfile session
.\src\scripts\pwsh\devEnvironment\Ensure-DevProfile.ps1            # report only
.\src\scripts\pwsh\devEnvironment\Ensure-DevProfile.ps1 -PassThru  # also emit objects (Name, Found, CommandType, Source, UsedBy)
.\src\scripts\pwsh\devEnvironment\Ensure-DevProfile.ps1 -RestoreShims
```

It checks `pwsh`, `git`, `gh`, `pac`, `python`, `node`, `7z`, `code`, and `copilot`, and prints what each
resolves to (an application path, or a function or alias shim from your profile) with an install hint for anything
missing.

**`pwsh/devEnvironment/Restore-CustomToolShims.ps1`** — for each tool in its catalog (`dotnet`, `7z`, `node`,
`npm`, `npx`, `gh`, `docker`, `pac`) it **skips** tools your profile already defines (your definitions win) and
tools already on `PATH`, otherwise looks in the known install locations (legacy `%USERPROFILE%` folders, WinGet
package folders, the Power Platform VS Code extension) and writes a one-line alias into this block at the end of
your profile:

```powershell
# >>> 578-EHRM managed tool shims (Restore-CustomToolShims.ps1) >>>
Set-Alias -Name node -Value "$env:USERPROFILE\...\node.exe"
# <<< 578-EHRM managed tool shims <<<
```

Everything outside the block is preserved byte-for-byte (including the file's BOM); a timestamped backup
(`<profile>.backup_yyyyMMdd_HHmmss`) is written before any change; the profile is written only when the shim
lines actually change; `-WhatIf` previews; `-Remove` deletes the block; the script pauses only when launched by
double-click from File Explorer (`-NoPause` suppresses that). WinGet paths contain version numbers, so re-run it
after upgrading a shimmed tool.

**Aliases, not wrapper functions.** An alias makes PowerShell run the executable itself, so arguments reach the
tool exactly as typed. A wrapper function such as `function gh { & "…\gh.exe" @Args }` receives a comma list like
`--json number,state,isDraft` as an array and passes it on as separate arguments, so the tool fails with
*unknown arguments* — a `gh` wrapper in a maintainer profile stopped the first v1.3.8 release run this way.
Function-style lines left in the managed block by earlier versions are converted on the next run. If your own
profile (outside the block) still wraps tools in functions, delete the wrappers for tools that are already on
`PATH` (for example `gh`) and replace the rest with `Set-Alias -Name <tool> -Value "<path to the executable>"`.

> **Why this changed in v1.3.8:** earlier versions *replaced the entire profile* with a fixed block whose
> hard-coded tool paths no longer exist on current machines, and the VS Code worktree task ran that
> automatically (most of the `Microsoft.PowerShell_profile.ps1.backup_yyyyMMdd_HHmmss` files next to your
> profile match its backup naming). The new behavior was verified against copies of a real profile: no change
> is made when the profile already provides every tool, and an add → re-run → `-Remove` cycle restores the
> original text exactly.

### Power Platform helpers

**`pwsh/powerPlatform/powerapps-web.ps1 -Action <name>`** — helper for the web-based Power Apps workflow (no
Power Apps Studio desktop client). All paths are resolved from the repository root, so it works from any folder.

| Action | What it does |
|---|---|
| `status` | Reports `src/powerApps/.unpacked/layoutDefault/` (with its `*.fx.yaml` count), `layoutSourceCode/` (with its `*.pa.yaml` count), the `.msapp` files in `src/powerApps/.msapp/`, and the `pac` CLI version. |
| `package` | Runs `pac canvas pack` on `src/powerApps/.unpacked/layoutDefault`, writes `dist/release/578EHRMTrainingApp.msapp` (`dist/` is git-ignored), and prints the import steps. |
| `open-portal` | Opens `https://make.powerapps.com` with a short web-workflow reminder. |
| `open-source` | Opens `src/powerApps/.unpacked/layoutDefault` in VS Code (`code`). |
| `help` (default) | Lists the actions. |

The action is positional, so `powerapps-web.ps1 status` and `powerapps-web.ps1 -Action status` are equivalent.

> **v1.8.7 note:** plain `pac` cannot produce `layoutDefault/` for the v1.8.7 export (PA3999, below), so the tracked copy was made by `CLI-UnpackCanvasLayouts.ps1`. `status` and `open-source` work with it, but do not run `package` on it — it is a patched, review-only copy. Import the exported `.msapp` directly.

See [`../powerApps/README.md`](../powerApps/README.md) for the Canvas app itself.

**`pwsh/powerPlatform/CLI-UnpackCanvasLayouts.ps1`** — from v1.8.7 the exported app contains the modern data grid
(`modernDataGrid` 1.8.0), whose template declares seven properties twice (one copy for each state of the
`Controls.ModernDataGridPagination` feature gate). `pac canvas unpack --layout SourceCode` handles this, but the
classic parser used by `--layout Experimental` **and by omitting `--layout`** fails with
*PA3999: Unable to parse template file modernDataGrid*. The script unpacks the newest `src/powerApps/.msapp/*.msapp`
into each requested layout; for a classic layout that fails with PA3999 it removes the duplicate
`disabledForFeatureGate` entries from a **temporary copy** of `References\Templates.json` and unpacks that copy.
The original `.msapp` is never changed, and the patched output is for review and diffing only.

```powershell
.\src\scripts\pwsh\powerPlatform\CLI-UnpackCanvasLayouts.ps1 -Overwrite                     # all three layouts
.\src\scripts\pwsh\powerPlatform\CLI-UnpackCanvasLayouts.ps1 -Layout Default -OutputRoot "$env:TEMP\canvasReview"
```

**`pwsh/powerPlatform/CLI-FilterCanvasApps.ps1`** — `pac canvas list` only prints three columns, but the API
behind it returns ~140 fields per app. This script reads the environment from your active `pac auth` profile,
gets a token with `pac auth token` (no sign-in prompt), calls the same API, flattens every field into a column,
and filters on any of them (`-SearchString`, `-SearchColumn`, `-ElevatedOnly`); it falls back to the three
`pac canvas list` columns if the API call fails. Running it prints the matches and leaves them in
`$FilteredCanvasApps`; dot-sourcing it only loads `Get-FilteredCanvasApps`.

```powershell
.\src\scripts\pwsh\powerPlatform\CLI-FilterCanvasApps.ps1                      # apps created by the default author
.\src\scripts\pwsh\powerPlatform\CLI-FilterCanvasApps.ps1 -ElevatedOnly        # apps you own, co-own, or can edit
Get-FilteredCanvasApps -SearchString '578 EHRM Training App' -SearchColumn Name | Select-Object Name, AppId, ModifiedOn
```

It was imported unchanged (v1.3.8) from the maintainer's sibling *Employee Recognition App* workspace; only its
help text and license header were adapted. It is the building block for the proposed one-click canvas-app sync
script (item **E-01** of the local-only [enhancement action plan](#enhancement-action-plan-local-only)).

### Repository maintenance

**`pwsh/repoMaintenance/backupProject.ps1`** — zips the **entire project folder** (including `.git`, hidden
files, and git-ignored local content such as `archive/`) with the built-in .NET ZipArchive engine (the engine
behind `Compress-Archive`) into `%TEMP%`, tests it (`7z t` when 7-Zip is available, otherwise a full .NET read of
every entry), moves it to `archive/backup/yyyy.MM.dd-HH.mm.ss_GHEC-US-Repo.zip`, tests it again, and prints a
SUCCESS or FAILED summary (exit 0 / 1).

```powershell
.\src\scripts\pwsh\repoMaintenance\backupProject.ps1                        # waits 15 s first (Ctrl+C to cancel)
.\src\scripts\pwsh\repoMaintenance\backupProject.ps1 -DryRun -DelaySeconds 0
```

`archive/backup/` itself is excluded, so a backup never contains the earlier backups (before v1.3.8 each run
re-zipped every previous one). Unreadable files (for example locked by another process) are skipped and listed.
A v1.3.8 dry run counted about **6,600 files / 11.7 GB** uncompressed, so a full run takes a while on the
network drive and needs several GB free in `%TEMP%`. Treat the backups as local-only: never share or commit them.

**`pwsh/repoMaintenance/Convert-ChangelogToPowerFxHtml.ps1`** — turns the root `CHANGELOG.md` into the Power Fx
`HtmlText` formula used by the canvas app's Help screen (`ReleaseNotes` screen, control `htmlText_releaseNotes`,
shown to admins). It parses the Keep a Changelog headings, `> ` notes, nested bullets, bold, italic, code, and links,
drops the `[Unreleased]` placeholder bullets, HTML-encodes everything (no double quotes, so the HTML is one Power Fx
string), and points relative links at the public mirror. Run it after each CHANGELOG update:

```powershell
.\src\scripts\pwsh\repoMaintenance\Convert-ChangelogToPowerFxHtml.ps1 -CopyToClipboard   # paste into HtmlText in Studio
.\src\scripts\pwsh\repoMaintenance\Convert-ChangelogToPowerFxHtml.ps1 -MaxVersions 0 -PaYamlPath <syncDir>\ReleaseNotes.pa.yaml
```

The formula is always written to `tmp/releaseNotes/releaseNotesHtmlText.txt` (git-ignored). `-PaYamlPath` replaces
the control's `HtmlText` in a Canvas Authoring sync folder, ready to compile. The default shows the newest 12
versions plus a link to the full CHANGELOG, which keeps the formula (about 90 KB) light in Studio.

## Local-only tools (git-ignored)

These files exist only in the maintainer's workspace (any `local/` folder is git-ignored). They are listed here
so the folder structure is fully documented; sensitive details stay in the scripts themselves.

| Path | Language | What it does |
|---|---|---|
| `pwsh/local/canvasDiff/` | PowerShell | Five-stage Canvas source diff (below). |
| `pwsh/local/devEnvironment/Backup-VSCodeToOneDrive.ps1` | PowerShell | Machine-level backup of all VS Code settings, extensions, state, and (optionally) the app into a dated OneDrive folder, with a generated double-click restore tool. `-DryRun` previews. |
| `pwsh/local/powerPlatform/createArchivalApp.ps1` | PowerShell | Creates a dated Desktop scaffold (`.zip`, `.msapp`, `.local`, `.unpacked\layoutDefault`, `.unpacked\layoutSourceCode`) and mirrors `src/powerApps/` into `archive/src/powerApps/vX.Y.x/vX.Y.Z/` (version from the `.zip`, else the `.msapp` name). |
| `pwsh/local/sharePoint/exportSuperUserListData.ps1` | PowerShell | PnP.PowerShell export (interactive MFA sign-in) of *SuperUserList* and *Desk Reservations* to timestamped CSVs in `src/analytics/tms/lists/` — the dashboard's inputs. |
| `pwsh/local/sharePoint/sharePointListWebRequest.ps1` | PowerShell | Educational proof of concept of the same export through the raw SharePoint REST API; authentication is intentionally left to build. |
| `python/local/canvasDiff/v1.1.20_*.py` | Python | Standard-library equivalents of the canvas-diff stages (inventory, real-change-vs-churn, screen diffs) plus a SARIF App Checker report parser. |
| `python/local/csvToDashboard/csv_to_dashboard.py` | Python | Turns any CSV into a self-contained interactive `dashboard.html` (standard library only). |
| `python/local/tmsAnalytics/tmsEhrmDailySummary.py` | Python | Appends a daily *Total Users / Completed / Incomplete* row for EHRM programs from the newest TMS export to a Power BI-ready trend CSV (`--dry-run`, `--date`, `--raw`, `--summary`). |
| `node/local/installPowerPlatformSkills.js` | Node.js | Vendored, unmodified copy of `scripts/install.js` from [microsoft/power-platform-skills](https://github.com/microsoft/power-platform-skills) (third-party; registers that plugin marketplace for Claude Code / GitHub Copilot). |

**Canvas diff pipeline** (`pwsh/local/canvasDiff/`, migrated in v1.3.8 from hard-coded scratch scripts in
`tmp/canvasDiff_v1.3.5/`). With no arguments, every stage compares the newest archived unpacked tree below the
current `.msapp` version (both the dual-layout `…\.unpacked\layoutDefault` and the classic `…\.unpacked` archive
layouts are recognized) against `src/powerApps/.unpacked/layoutDefault`, writing to `tmp/canvasDiff_v<new>/`;
`-OldUnpacked`, `-NewUnpacked`, and `-OutDir` override that. Run the stages in order with the same `-OutDir`:

| Stage | Script | Output |
|---|---|---|
| 1 | `Invoke-CanvasDiffInventory.ps1` | `classified.json` — every file Added / Removed / Modified / Unchanged (SHA-256) |
| 2 | `Invoke-CanvasDiffUnified.ps1` | `diffs\*.diff` + `diffstat.json` — `git diff --no-index` for significant modified files |
| 3 | `Invoke-CanvasDiffSignal.ps1` | `signal.txt` — screen diffs with platform-noise property lines removed |
| 4 | `Invoke-CanvasDiffTrueDelta.ps1` | `trueDelta.txt` — set-based semantic delta per screen |
| 5 | `Invoke-CanvasDiffTrueDeltaSplit.ps1` | `delta\*.txt` — the stage-4 delta, one sorted file per screen |

`canvasDiffCommon.ps1` holds the shared defaults and the noise-property list. Regression-tested in v1.3.8
against the original v1.3.5 run: identical classification counts, diffstat entries, `trueDelta.txt`, and per-screen
delta files; the only differences are the original run's mis-decoded characters (code page 437 mojibake), which
the new stage 2 avoids by decoding `git` output as UTF-8.

**Python environment.** Run the Python tools with the project's local venv
(`%USERPROFILE%\.venvs\578-ehrm-tms\Scripts\python.exe`, pandas installed) — never a venv on the `S:` share
(see [`.github/copilot-instructions.md`](../../.github/copilot-instructions.md)).

## Related scripts that live elsewhere (by design)

| Location | Why it is not in `src/scripts/` |
|---|---|
| `docs/release-notes/releaseTemplates/enterpriseCommitGuide.ps1`, `postEnterpriseCommitArchival.ps1`, `repoPushMirror_toKCoderVA.ps1` (git-ignored) | The release-cycle orchestration (branch → commit → PR → checks → merge → tag → release → draft rotation → public mirror) operates on the release templates in the same folder and self-locates from there; it was deliberately moved out of `src/scripts/pwsh/` in v0.3.x and is referenced by that path in the `.github/skills/enterprise*` skills. |
| [`.github/hooks/`](../../.github/hooks/) (`session-auto-commit/`, `session-logger/`) | GitHub Copilot agent hooks (`hooks.json` + `.sh`); Copilot only loads them from `.github/hooks/`. |
| `src/analytics/tms/csv_crossJoiner.html` (git-ignored) | Browser tool that produces the cross-joined TMS training CSV; part of the work-in-progress TMS area, which is fully excluded from the public mirror until it is organized for release. |
| [`src/powerAutomate/SendReminders/v1.0.12_composeHTMLReminderEmail.html`](../powerAutomate/SendReminders/v1.0.12_composeHTMLReminderEmail.html) | HTML e-mail design used by a flow — content, not a script. |

## VS Code tasks

[`.vscode/tasks.json`](../../.vscode/tasks.json) wires two of these helpers into the workspace: **Setup: Ensure
dev profile & tool shims** (`pwsh/devEnvironment/Ensure-DevProfile.ps1`, configured with
`runOn: worktreeCreated` and `inAgents: true`) and **Power Apps: Status overview**
(`pwsh/powerPlatform/powerapps-web.ps1 -Action status`), alongside the `pac` canvas pack/unpack and solution
export/unpack tasks.

## Archive of the v1.3.8 reorganization

Before anything was changed, the complete folder (plus the script files migrated in from other folders) was
copied to `archive/src/scripts/v1.3.x/v1.3.7/` (git-ignored, local-only):

- `snapshot/` — a verbatim, restorable image using repository-relative paths (`snapshot/src/scripts/…`,
  `snapshot/tmp/canvasDiff_v1.3.5/…`, `snapshot/src/analytics/local/…`).
- `deprecated/` — every retired duplicate or superseded version, renamed `v1.3.7_deprecated_<original name>`
  under its original repository-relative folder.
- `_ARCHIVE_NOTES.md` — date, reasons, the full old → new path map, and restore instructions.

Retired: the byte-identical `v1_` copies of the SharePoint scripts, the `v1`–`v4` predecessors of the TMS daily
summary script (`v0` was promoted), three byte-identical copies of the CSV dashboard script, the unfinished
`download-canvas-app.ps1` draft (superseded by the E-01 specification in the local-only action plan), and the
older license-less copy of the dashboard from `src/analytics/local/`. Two duplicate 44 MB TMS CSV exports were
moved out of the scripts tree into the snapshot; the canonical copies remain in `src/analytics/tms/lists/`.

## Enhancement action plan (local-only)

`src/scripts/v1.3.8_enhancementActionPlan.md` is a **local-only, git-ignored** developer document (rule
`/src/scripts/*_enhancementActionPlan.md` in [`.gitignore`](../../.gitignore)); it exists only in the maintainer's
workspace and is intentionally not published. It analyzes what these tools do for the project and proposes 17
enhancements — led by a one-click canvas-app **archive → rescaffold → download → unpack → Copilot difference
analysis** script, a git-hook installer, a release-readiness preflight, and automated script tests — each with
scope, risks, and decisions to make before a future coding agent is approved to implement it. Tools that come
out of that plan will be documented here when they ship.

## Component history

| Version | Change |
|---|---|
| Unreleased | Added `pwsh/repoMaintenance/Convert-ChangelogToPowerFxHtml.ps1` (CHANGELOG.md → Help screen `htmlText_releaseNotes` formula) and `python/userGuide/buildRegistrationGuide.py` (registration user guide + Help screen tutorial text). |
| v1.8.7 (2026-12-11) | Added `pwsh/powerPlatform/CLI-UnpackCanvasLayouts.ps1` (multi-layout canvas unpack with the PA3999 `modernDataGrid` workaround). Added `python/learningLabExplorer/buildLearningLabExplorer.py`, the generator for the GitHub Pages class registration page (`docs/index.html`, explorer v7), with its images in `assets/images/learningLabExplorer/`. |
| v1.3.8 (2026-11-13) | Reorganized into `html/`, `pwsh/{devEnvironment,gitHooks,powerPlatform,repoMaintenance,local}/`, `python/local/`, `node/local/` (dashboard renamed `superUserRegistrationDashboard.html`; hooks moved under `pwsh/`). Pre-change snapshot and retired duplicates archived under `archive/src/scripts/v1.3.x/v1.3.7/`. `Ensure-DevProfile.ps1` became a non-blocking tool check; `Restore-CustomToolShims.ps1` now maintains a delimited block of alias shims instead of overwriting the profile (wrapper-function shims split comma-separated arguments); `backupProject.ps1` no longer re-zips earlier backups and creates `archive/backup/` before moving; `powerapps-web.ps1` is repository-root anchored and reports both unpacked layouts; `pre-commit.ps1` no longer blocks its own source; `CLI-FilterCanvasApps.ps1` imported. Local tools fixed (wrong repository root in `createArchivalApp.ps1`, wrong *Desk Reservations* site in the SharePoint export) and the canvas-diff scripts migrated from `tmp/` and parameterized. A local-only enhancement action plan was prepared (git-ignored). |
| v1.3.7 | Added the Super User Registration dashboard (`exec-dashboard-v4.html`) and this README. |
| v1.1.20 | Re-enabled the `pre-commit` and `pre-push` hook scripts (previously disabled stubs). |

## See also

- [Repository README](../../README.md) and [CHANGELOG](../../CHANGELOG.md)
- [Analytics README](../analytics/README.md) — Power BI, SQL, and the dashboard's place beside them
- [Canvas app README](../powerApps/README.md) — the app these Power Platform helpers serve
- [Security policy](../../.github/SECURITY.md) — vulnerability reporting and best practices

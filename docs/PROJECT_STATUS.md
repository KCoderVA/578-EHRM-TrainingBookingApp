# Project Status

This document describes the current public state of the 578 EHRM Training App repository and what is included/excluded as of the latest release.

## Status summary (v1.8.43)

- **Release type (v1.8.43)**: Feature (Schedule Explorer v9 two-step role picker + redesigned master schedule workbook with counted seats)
- **Project release**: v1.8.43 (2026-12-16).
- **Registration page: Schedule Explorer v9** ([`docs/index.html`](index.html)). Step 1 picks an area (16 areas); step 2 picks the exact EHRM role from a short list grouped by specialty or job family, with *Most common* roles first, area guidance, *pick this if* text, *Same classes as* hints and a final *Specialized roles* section. Search covers every role. Role names, sessions, seats and role-to-class data are unchanged (navigation only). Taxonomy data: [`src/scripts/python/learningLabExplorer/data/`](../src/scripts/python/learningLabExplorer/data/).
- **Master schedule workbook:** [`v1.8.42_userMasterScheduleListRedesign.xlsx`](../src/sharePoint/list/users_MasterScheduleList/) with Sessions, SessionRoles, Registrations, Roles, Topics and ColumnGuide sheets. Seats are counted from registrations (never incremented); a serialized Power Automate flow would recount, waitlist and write the e-mail list. **Design only: the canvas app and flows are not changed yet.**
- **Tested (2026-12-16):** role picker in a browser (steps, back, search, dark mode, narrow width, no console errors); workbook formulas recalculated in LibreOffice with no errors. Excel desktop not tested.
- **Next:** build the `User_TrainingSessions` list, the two new *Desk Reservations* columns and the recount flow; then change SUBMIT to only create the reservation. The v1.8.42 follow-ups below remain open.

### Previous release (v1.8.42)

- **Release type (v1.8.42)**: Feature (Schedule Explorer v8 from colleague feedback + canvas app v1.8.40 → v1.8.42 virtual Microsoft Teams classes)
- **Project release**: v1.8.42 (2026-12-15). v1.8.41 was never released; the repo version now matches the live canvas app.
- **Registration page: Schedule Explorer v8** ([`docs/index.html`](index.html)), redesigned from colleague feedback. It works like a shopping site: **My Class List** replaces *pending list*; adding a class opens the list; the list pop-up has only **Keep Browsing For More Classes** and **Proceed to Checkout ↗**; checkout clears the list and resets the page, keeping the role. Other changes: a gold **My Active Classes ↗** button opens the app home screen; the filter bar holds only Sort by, Class and More filters; the header statistics, seat counts and *one classroom* notice are gone; times show **CST/CDT**; virtual (Microsoft Teams, building 888/999) classes are labelled and say the Join link will be e-mailed.
- **Fresh start on every visit:** the page saves nothing in the browser. It deletes old `llRegistration_*` keys, resets restored form values, strips URL extras, and reloads when shown from the Back/Forward cache. GitHub Pages still lets browsers cache the page itself for about 10 minutes.
- **Canvas app: v1.8.42 live app** (coauthoring). It labels virtual sessions on `scrnHtmlRegistration` and `MyAppts`, and tags the reservation, confirmation e-mail and Outlook invite as Microsoft Teams, using `VirtualEvent_TeamsLink_url` when it is filled in. Snapshots: [`src/powerApps/coauthoring/`](../src/powerApps/coauthoring/) `v1.8.42_{App,MyAppts,scrnHtmlRegistration}.pa.yaml` (the other three screens stay at `v1.8.40_*`).
- **Public URLs (GitHub Pages serves `docs/` from `main`):** registration page <https://kcoderva.github.io/578-EHRM-TrainingBookingApp/> · user guide <https://kcoderva.github.io/578-EHRM-TrainingBookingApp/userGuides/>. The page footer links to the guide.
- **Tested (2026-12-15):** fresh-start behaviour in a browser (reload and Back/Forward reopen the role picker with an empty list; other sites' storage untouched); canvas compile 0 errors.
- **Released with `enterpriseCommitGuide.ps1`** (commit, PR, merge, tag `v1.8.42`, release notes, public mirror).
- **Next release (v1.9.0 or v2.0.0):** Save and Publish in Studio, export the `.msapp`, and unpack it with `CLI-UnpackCanvasLayouts.ps1` so the tracked `src/powerApps/` source catches up from v1.8.7.
- **Known issues / follow-ups:**
  - The user guide still shows the v1.8.40 page wording and screenshots (*pending list*, *Review Selections & Confirm Availability*).
  - Test **My Active Classes** and a virtual (888/999) session end to end.
  - The v1.8.40 follow-ups below are still open.
- **Component versions**: Canvas app **v1.8.42** live (tracked `.msapp` still v1.8.7). Power Automate, SharePoint schema docs, Analytics, and `src/solution.xml` unchanged.

### Previous release (v1.8.40)

- **Release type (v1.8.40)**: Feature (canvas app v1.8.7 → v1.8.40 through live coauthoring + Schedule Explorer v7.1 + user guide)
- **Project release**: v1.8.40 (2026-12-15)
- **Canvas app: v1.8.40 live app.** The changes were made through Canvas Authoring coauthoring. Reference snapshots are in [`src/powerApps/coauthoring/`](../src/powerApps/coauthoring/) as `v1.8.40_{App,MyAppts,Reservation,scrnHtmlRegistration,scrnHtmlSuccess,ReleaseNotes}.pa.yaml`.
  - **Hand-off:** sessions match their `User_MasterScheduleList` and *Desk Reservations* rows; the User Learning Lab schedule is Central time and is no longer shifted.
  - **`scrnHtmlRegistration`:** agreement pop-up over a spinner, people pickers, session cards, a *NOT SUBMITTED YET* banner, a *SUBMIT n registration request(s) now* button, and a submit spinner.
  - **Shared classroom seats:** one class + start time is one room shared by every role. Seats taken are the larger of the active reservations across all roles and the list's highest Taken. Submit and all three cancel buttons (`MyAppts` `btnConfirmDelete_1`, `Reservation` `btnConfirmDelete_2` / `_6`) write every role row with `Patch(…, ForAll(Filter(…)))`.
  - **`scrnHtmlSuccess`:** failed sessions are listed first as red cards, with a failure pop-up and a red *Pick a different session* button.
  - **Help (`ReleaseNotes`):** a 14-step illustrated tutorial.
  - **Developer tools:** debug panels and a DEV *Load 6 test sessions* button, gated to the developer.
- **Registration page: Schedule Explorer v7.1** ([`docs/index.html`](index.html)). Choosing on the page is separated from submitting in the app: the button reads *Review Selections & Confirm Availability ↗*, it shows the room seats shared by all roles, warns about overlapping role names, and opens the pending list automatically after *Add*.
- **New documentation and tools:** the Learning Lab registration user guide ([`userGuides/v1.8.33_learningLabRegistrationGuide.md`](userGuides/v1.8.33_learningLabRegistrationGuide.md), Pages [`userGuides/index.html`](userGuides/index.html), 13 screenshots); `.github/agents/canvasCoauthoring.agent.md`; `src/scripts/pwsh/repoMaintenance/Convert-ChangelogToPowerFxHtml.ps1`; `src/scripts/python/userGuide/buildRegistrationGuide.py`; `src/scripts/pwsh/powerPlatform/download-canvas-app.ps1`.
- **Runtime-tested (2026-12-15):** the failure pop-up on `scrnHtmlSuccess` (a full *Consult to Dietitian* session was skipped and shown in red while the other request submitted) and the seat give-back on the `MyAppts` / `Reservation` cancel buttons.
- **Released with `enterpriseCommitGuide.ps1`** (commit, PR, merge, tag `v1.8.40`, release notes, public mirror).
- **Next release (v1.9.0 or v2.0.0):** Save and Publish in Studio, export the `.msapp`, and unpack it with `CLI-UnpackCanvasLayouts.ps1` so the tracked `src/powerApps/` source catches up from v1.8.7.
- **Known issues / follow-ups:**
  - The reminder e-mail shows class times as raw UTC.
  - *My Reservations* labels User Learning Lab classes as "Super User Learning Lab".
  - The debug panels and DEV buttons must be removed before production.
  - Day 1 / Day 2 registrations are not linked (cascade cancel is proposed).
  - It is not decided whether denied or pending requests should hold a seat.
  - See `CHANGELOG.md` `[1.8.40]`.
- **Component versions**: Canvas app **v1.8.40** live (tracked `.msapp` still v1.8.7 until exported). Power Automate, SharePoint schema docs, Analytics, and `src/solution.xml` are unchanged from v1.8.7. The app now writes the `User_MasterScheduleList` seat columns on every role row; those columns are not in the schema docs yet.

### Previous release (v1.8.7)


- **Release type (v1.8.7)**: Feature (canvas app re-export + registration page) — the canvas app is re-exported from Power Apps Studio as **v1.8.7** (v1.3.5 → v1.8.7) and the GitHub Pages site becomes the **Learning Lab class registration page** ([`docs/index.html`](index.html), generated by `src/scripts/python/learningLabExplorer/buildLearningLabExplorer.py` from the schedule CSV exports): employees pick their role, filter and sort the classes offered to it, read class descriptions, keep up to 6 sessions on a pending list (multi-day classes add every day), and open the canvas app with all of them in one link. The v1.8.7 canvas export adds the deep-link landing screens (`scrnHtmlRegistration`, `scrnHtmlSuccess`), `MasterScheduleList` room-capacity tracking on booking and cancellation with an overbooked guard, a manager-lookup fallback chain, and new schedule-admin screens (`ManageSchedule`, `ManageSchedule_1`) — 28 screens (was 20). A new script (`src/scripts/pwsh/powerPlatform/CLI-UnpackCanvasLayouts.ps1`) works around the `pac canvas unpack` **PA3999 `modernDataGrid`** error that blocks the classic layouts. Also fixes `release.yml`, which failed after every release. *These changes were first merged in PR #31 under the provisional label v1.3.9 (never tagged); v1.8.7 replaces that label.*
- **Project release**: v1.8.7 (2026-12-11)
- **Known canvas issues in this export** (see [`src/powerApps/v1.8.7_knownIssues.md`](../src/powerApps/v1.8.7_knownIssues.md)): the rebuilt hand-off screens prepared in the coauthoring session are **not** in the export (KI-01; reference copies in [`src/powerApps/coauthoring/`](../src/powerApps/coauthoring/)); `BindingErrorCount` is **153** (was 3; KI-02); the capacity update after booking reads a variable that is never set (KI-03); a commented test line names a VA employee and must be removed before the public mirror sync (KI-08).
- **Post-release actions (maintainers only)**: (1) open the app in Power Apps Studio and confirm whether the coauthoring edits are in the published app; if they are, re-export the `.msapp` and unpack it again so the tracked source catches up (R-01 in [`v1.8.7_recommendations.md`](../src/powerApps/v1.8.7_recommendations.md)); (2) fix the capacity defects and the binding errors before relying on `MasterScheduleList` seat counts (R-02, R-03); (3) remove the named-employee comment (R-04); (4) test one hand-off end to end from the registration page — a single-day class and a two-day class — and confirm the `Desk Reservations` rows, the backup rows, and the `MasterScheduleList` capacity changes; (5) rerun the page generator whenever the schedule CSV changes. The Student 1-Week Reminder go-live steps from v1.3.7 (below) are still pending.
- **Component versions (current baseline)**:
  - Canvas app: **v1.8.7** tracked package (`src/powerApps/.msapp/v1.8.7_578EHRMTrainingApp.msapp`; unpacked to `.unpacked/layoutSourceCode/` and `.unpacked/layoutDefault/` — the classic layout was produced with the PA3999 workaround script and is review-only) — see [src/powerApps/README.md](../src/powerApps/README.md) and the `v1.8.7_*` analysis docs ([diff](../src/powerApps/v1.8.7_diffAnalysis.md), [summary](../src/powerApps/v1.8.7_changeSummary.md), [known issues](../src/powerApps/v1.8.7_knownIssues.md), [roadmap](../src/powerApps/v1.8.7_recommendations.md)).
  - Power Automate: **five flows** (unchanged) — `AppUserList` v0.1.1, `SendReminders` (class-confirmation flow v0.2.0 and the Student 1-Week Reminder flow v1.4.0, still in test mode), `CreateBackups` v0.1.0, and `parseTMSReportsToSharePoint` v1.0.0 (v1.3.0 / v1.3.6 development snapshots included but unreleased). See [src/powerAutomate/README.md](../src/powerAutomate/README.md).
  - SharePoint: v1.0.12 (unchanged in git). The v1.8.7 app reads and writes `MasterScheduleList` capacity columns and its connector metadata shows new columns; the schema docs are not yet updated (KI-16) — see [src/sharePoint/README.md](../src/sharePoint/README.md).
  - Analytics: Power BI assets unchanged — see [src/analytics/README.md](../src/analytics/README.md).
  - Scripts & tools: new Learning Lab page generator (`src/scripts/python/learningLabExplorer/`) and canvas unpack script (`src/scripts/pwsh/powerPlatform/CLI-UnpackCanvasLayouts.ps1`) — see [src/scripts/README.md](../src/scripts/README.md).
  - `src/solution.xml`: v1.8.7 (version and description edited by hand to match the canvas export; regenerate with `pac solution export` when root components or connection references change).
### Earlier release (v1.3.8)

- **Release type (v1.3.8)**: Maintenance (developer tooling + documentation) — reorganized `src/scripts/` into a language-first / purpose-second layout and repaired several developer scripts (tool-shim restore, `backupProject.ps1`, the `pre-commit` hook, folder-independent paths); imported `CLI-FilterCanvasApps.ps1`. No Canvas app, Power Automate, SharePoint schema, or solution-manifest changes.
- **Project release**: v1.3.8 (2026-11-13)
- **Post-release actions (maintainers only)**: re-point installed git hook wrappers at `src/scripts/pwsh/gitHooks/`, update shortcuts to moved scripts, and replace tool wrapper functions in your PowerShell profile with aliases (see [src/scripts/README.md → Dev environment](../src/scripts/README.md#dev-environment)).

### Earlier release (v1.3.7)

- **Release type (v1.3.7)**: Feature — adds the **Student 1-Week Reminder** Power Automate flow (component v1.4.0): a daily 7:00 a.m. Central run that emails and Teams-messages every student whose class starts within the next 7 days (manager copied when a valid `@va.gov` address exists) and stamps the reservation so nobody is reminded twice. Also stages two unreleased development snapshots of the TMS ingestion flow, the browser-based Super User Registration dashboard (shipped as `src/scripts/exec-dashboard-v4.html`; renamed in v1.3.8), and a documentation catch-up. No Canvas app, SharePoint schema, or solution-manifest changes.
- **Project release**: v1.3.7 (2026-11-12)
- **Post-import actions (Student 1-Week Reminder flow)**: import the legacy package (**Create as new**, so the v0.2.0 flow is not replaced) → map the SharePoint / Outlook / Teams connections → confirm the internal column names → run in **test mode** (`varTestMode = true`; test runs still stamp the reservations they touch) → **clear `reminderStudent1wPreClass_text` on the rows stamped during testing** → switch live (`varTestMode = false`) → turn the flow **Off after the Dec 9, 2026 classes**.

### Earlier release (v1.3.6)

- **Release type (v1.3.6)**: Patch / Documentation — added the GitHub Pages project overview [`docs/index.html`](index.html) (executive summary, KPI tiles, charts, screenshots, architecture, data model, flows, import QuickStart, roadmap) plus a `docs/.nojekyll` marker. No Canvas app, flow, SharePoint, or analytics changes.
- **Project release**: v1.3.6 (2026-10-07)
- **Post-merge action**: enable GitHub Pages on the public mirror (*Settings → Pages → `main` / `/docs`*).

### Earlier release (v1.3.5)

- **Release type (v1.3.5)**: Feature / Minor — Canvas app data-source-modernization and reliability release (v1.1.20 → v1.3.5). Aligns the project-wide `VERSION` to the Canvas component version.
- **Highlights**: supervisor scheduling (`POCSUPERVISOR`) re-based from the national `Learning Lab Sessions` list onto the app-owned `MasterScheduleList` (new `scenarioDescription_multitext` column + in-app back-fill); the `Success` screen was corrected (`BindingErrorCount` 24 → 3, closing v1.1.20 KI-02); `ManageUsers` captures richer Entra/Graph profile + manager-chain data; live Graph people-pickers; the unused Microsoft Teams connector was removed (closing KI-03); the `Screen1` Power BI dashboard was re-pointed and re-enabled; and an app-wide classic → modern control migration completed (raising an accessibility backlog tracked in the v1.3.5 known-issues doc).
- **Project release**: v1.3.5 (2026-09-29)
- **Component versions**:
  - Canvas app: **v1.3.5** — see [src/powerApps/README.md](../src/powerApps/README.md); the `v1.3.5_*` analysis docs (diff, summary, known issues, roadmap) were retired from `src/powerApps/` in v1.8.7 and remain in git history (tag `v1.3.8`).
  - Power Automate: four flows — `AppUserList`, `SendReminders`, `CreateBackups`, and `parseTMSReportsToSharePoint` — unchanged this cycle. See [src/powerAutomate/README.md](../src/powerAutomate/README.md).
  - SharePoint: app lists + national EHRM **Sandbox** reference lists (`.url` shortcuts) + Learning Labs Library; the app now uses a new `MasterScheduleList.scenarioDescription_multitext` column (schema extraction deferred). See [src/sharePoint/README.md](../src/sharePoint/README.md) and [src/sharePoint/v1.0.12_differenceAnalysis.md](../src/sharePoint/v1.0.12_differenceAnalysis.md).
  - Analytics: Power BI `Signup Tool` (`.pbit` tracked) + `SuperUserDashboard-Final` (WIP) + TMS reporting. The internal `578 EHRM Training Details Reports.pbix` uses the canonical SharePoint CSV maintained by the `parseTMSReportsToSharePoint` flow. See [src/analytics/README.md](../src/analytics/README.md). *(The `src/analytics/tms/` area is local-only and excluded from the public repo pending a future release.)*

## Release history

| Version | Date | Type |
|---------|------|------|
| v1.8.43 | 2026-12-16 | Feature (role picker + schedule workbook) — Schedule Explorer v9 two-step role picker (area, then role; role taxonomy data) and a redesigned master schedule workbook with counted seats, Teams link placeholders and registered-student e-mails; `buildMasterScheduleWorkbook.py` |
| v1.8.42 | 2026-12-15 | Feature (registration page + virtual classes) — Schedule Explorer v8 from colleague feedback: shopping-style *My Class List* with *Proceed to Checkout ↗* that clears the list, *My Active Classes ↗* button, smaller filter bar, seat counts and header statistics removed, CST/CDT labels, virtual Microsoft Teams classes, fresh start on every visit; canvas app v1.8.40 → v1.8.42 virtual-class labels and reservation/e-mail/invite tagging through live coauthoring |
| v1.8.40 | 2026-12-15 | Feature (canvas coauthoring + registration page) — canvas app v1.8.7 → v1.8.40 through live coauthoring: deep-link match fix, `scrnHtmlRegistration` / `scrnHtmlSuccess` redesigns, *NOT SUBMITTED YET* final step with submit spinner, shared classroom seats across all roles (submit and every cancel button write all role rows), failure pop-up for full sessions, 14-step illustrated Help tutorial; Schedule Explorer v7.1; user guide; coauthoring agent file; changelog → Help converter; `.msapp` export deferred to the next release |
| v1.8.7 | 2026-12-11 | Feature (canvas re-export + registration page) — canvas app v1.3.5 → v1.8.7: Learning Lab deep-link landing screens, `MasterScheduleList` room-capacity tracking with overbooked guard, manager-lookup fallback, `ManageSchedule` admin screens, 20 → 28 screens, 7 new modern control packages, Office 365 Groups connector (unused); known issues: coauthoring rebuild not in export, BindingErrorCount 3 → 153, undefined capacity variable; GitHub Pages site replaced by the Learning Lab class registration page (`docs/index.html`, generated by `buildLearningLabExplorer.py`); `CLI-UnpackCanvasLayouts.ps1` added (PA3999 `modernDataGrid` workaround); `release.yml` duplicate-release and mirror failures fixed; supersedes the untagged provisional v1.3.9 label (PR #31) |
| v1.3.8 | 2026-11-13 | Maintenance (developer tooling) — reorganized `src/scripts/` into a language-first layout (dashboard renamed `html/superUserRegistrationDashboard.html`, hooks moved to `pwsh/gitHooks/`, private tooling under git-ignored `local/` folders); repaired the tool-shim restore (no more whole-profile overwrite), project backup (no nested backups, missing-folder fix), `pre-commit` self-match, and folder-independent paths; imported `CLI-FilterCanvasApps.ps1`; release documentation aligned; no Canvas / flow / SharePoint / solution changes |
| v1.3.7 | 2026-11-12 | Feature (Power Automate) — added the Student 1-Week Reminder flow (component v1.4.0: daily 7:00 a.m. Central email + Teams reminder for classes starting within 7 days, test mode, idempotent stamp); staged unreleased TMS-flow development snapshots (v1.3.0, v1.3.6) and the Super User Registration dashboard (`exec-dashboard-v4.html`); documentation catch-up; no Canvas / SharePoint / solution changes |
| v1.3.6 | 2026-10-07 | Patch (documentation) — added the GitHub Pages project overview `docs/index.html` (leadership KPIs/charts + developer architecture/import guide) and `docs/.nojekyll`; no component changes |
| v1.3.5 | 2026-09-29 | Minor (Canvas app) — v1.1.20 → v1.3.5: supervisor scheduling re-based from `Learning Lab Sessions` onto `MasterScheduleList` (new `scenarioDescription_multitext` column + in-app back-fill); `Success` binding errors 24 → 3 (KI-02 closed); richer Entra/Graph user + manager capture on `ManageUsers`; live Graph people-pickers; Microsoft Teams connector removed (KI-03 closed); `Screen1` Power BI re-pointed & re-enabled; app-wide classic → modern control migration (accessibility backlog noted). Project `VERSION` aligned 1.2.8 → 1.3.5 |
| v1.2.7 | 2026-09-16 | Minor (Power Automate / analytics) — added recurring TMS report email ingestion, canonical SharePoint CSV replacement, archive copies, Power BI lineage documentation, and source-level flow analysis/hardening guidance |
| v1.2.6 | 2026-09-11 | Patch (Canvas coauthoring proof of concept) — updated `DebuggingScreen.Height`, aligned the live app version, and validated coauthoring propagation |
| v1.1.20 | 2026-09-11 | Minor (Canvas app) — v1.0.12 → v1.1.20: re-architected `Confirm` booking-commit (orchestrator + verification timer + both-lists fallback cascade); rebuilt Help screen (Quick-Start guide + admin changelog); class picker re-pointed to Hines-scoped collections with new `MasterScheduleList.sessionActive_text` filter; `btnOutlook_*`/`btnPatch_*`/`timer_*` renames. Follow-ups: BindingErrorCount 0 → 24 on `Success` (KI-02, next patch); Teams connector intentional placeholder (KI-03) |
| v1.0.12 | 2026-08-25 | Major / production go-live — Canvas app v0.12.2 → v1.0.12: removed impersonation backdoor, hardened RBAC (default-to-`User`), single-student proxy registration, Learning Labs Library class picker, printable Power BI screen, series-vs-single cancellation, bulk SuperUser autosync; removed dead `CreateMeeting`/`Screen3` (21 → 20 screens); binding errors 120 → 0; partial modern-control migration. New `CreateBackups` flow + Teams reminders; national EHRM Sandbox reference lists; new `SuperUserDashboard-Final` PBI report + `tms/` staging |
| v0.12.3 | 2026-08-20 | Patch (Power Automate) — added `SendReminders` ("Send Email Reminder") flow; re-exported `AppUserList`; no Canvas app changes |
| v0.12.2 | 2026-08-12 | Feature (go-live readiness) — Canvas app v0.9.26 → v0.12.2: added `ManageUsers` + `CreateMeeting`, removed `alt_ManageDesks`/`Screen1`/`Screen2`, expanded data-source/list bindings, improved `Confirm` fallback/backup patch strategy, aligned app/manifest/package version strings, and reduced binding errors (`329 → 120`) |
| v0.9.26 | 2026-08-04 | Feature — Canvas app v0.8.14 → v0.9.26: `Desk Reservations` schema expanded ~40 columns, Class/Session Picker persisted, submitter/student identity split, attendee people-picker (book-on-behalf), POCSUPERVISOR reworked, `Desks` list normalized; project version realigned `0.8.16 → 0.9.26` (superseding 0.8.17) |
| v0.8.16 | 2026-07-28 | Feature — Canvas app v0.8.14 imported: app-wide RBAC engine, impersonation, zero-touch onboarding, training Class/Session Picker, new `alt_ManageDesks` CRUD screen, Dashboard redesign; project version realigned to `0.8.x` |
| v0.3.8 | 2026-07-28 | Patch — `src/analytics/` component added, `src/sharePoint/` restructured, `.gitignore` local-folder hardening, documentation catch-up |
| v0.3.7 | 2026-07-17 | Patch — app branding image assets, `backupProject.ps1`, release artifact rotation, enterprise script relocation |
| v0.3.6 | 2026-07-14 | Patch — `.gitignore` security hardening, data/archive file type rules, documentation catch-up |
| v0.3.5 | 2026-07-10 | Patch — automated release workflow scripts (`enterpriseCommitGuide.ps1`, `postEnterpriseCommitArchival.ps1`), Copilot prompt agents |
| v0.3.4 | 2026-07-09 | Feature — Canvas app v0.3.4: RBAC, smart scheduling, calendar modernization, UX improvements |
| v0.3.2 | 2026-07-07 | Patch — GHES compatibility fixes for release and version-bump workflows |
| v0.3.1 | 2026-07-07 | Patch — added Power Apps web development helper script |
| v0.3.0 | 2026-07-07 | Feature — GitHub Actions/workflows overhaul, VERSION file, repo automation |
| v0.2.1 | 2026-07-07 | Documentation patch — updated PROJECT_STATUS.md to reflect current project state |
| v0.2.0 | 2026-07-07 | Repository hygiene — `.gitignore` rewrite, IDE cache cleanup, template file restoration, workspace config enrichment |
| v0.1.1 | 2026-05-28 | Documentation & alignment — added PROJECT_STATUS, ARCHITECTURE, ALM-RUNBOOK; updated community files |
| v0.1.0 | 2026-05-27 | Release templates + AppUserList flow update to v0.1.0 |
| v0.0.2 | 2026-01-02 | Canvas app source unpacked; SharePoint binding fixes; screen behavior improvements |
| v0.0.1 | 2025-12-31 | Initial baseline — unpacked Canvas app, Power Automate sources, SharePoint samples |

See the root [CHANGELOG.md](../CHANGELOG.md) and [docs/release-notes/](release-notes/) for full details.

## What is in this repository

- **Unpacked sources** (for code review/diffing) for the Power Apps Canvas app and Power Automate flows; also includes `src/solution.xml` (Power Platform solution manifest, corrected in v0.3.4 to reflect 578 EHRM Training App identity and components).
- **Power Automate flows (five)**: `AppUserList`, `SendReminders` (class-confirmation v0.2.0 + the Student 1-Week Reminder flow v1.4.0, added v1.3.7), `CreateBackups`, and `parseTMSReportsToSharePoint` (v1.0.0, with unreleased v1.3.0 / v1.3.6 development snapshots). Importable legacy-package source lives in each flow's `.unpacked/` folder (plus re-exports where a flow was re-exported after import); see [src/powerAutomate/README.md](../src/powerAutomate/README.md).
- **Learning Lab class registration page**: [`docs/index.html`](index.html) — self-contained GitHub Pages page where employees pick their role, filter and sort the scheduled classes, read class descriptions, collect up to 6 sessions in a pending list, and open the canvas app with those sessions passed as URL parameters. Generated from the schedule CSV exports by [`buildLearningLabExplorer.py`](../src/scripts/python/learningLabExplorer/buildLearningLabExplorer.py) (v1.8.7). It replaced the v1.3.6 project overview page, which remains in git history.
- **Documentation & runbooks**: `config/architecture/ARCHITECTURE.md`, `config/runbooks/ALM-RUNBOOK.md` (local-only; git-ignored; folder relocated to `archive/src/config/` as of v0.3.8), component-level READMEs under `src/`, and release notes under `docs/release-notes/`.
- **VS Code workspace configuration**: task definitions for common PAC CLI operations (canvas pack/unpack, solution export/unpack), recommended extensions, editor settings.
- **Scripts, hooks & tools**: PowerShell dev-environment check (`pwsh/devEnvironment/Ensure-DevProfile.ps1`) and non-destructive tool-shim restore (`Restore-CustomToolShims.ps1`), Power Platform helpers (`pwsh/powerPlatform/powerapps-web.ps1`, `CLI-FilterCanvasApps.ps1`, `CLI-UnpackCanvasLayouts.ps1` — PA3999-safe multi-layout canvas unpack, added v1.8.7), workspace backup (`pwsh/repoMaintenance/backupProject.ps1`), pre-commit/pre-push hook sources (`pwsh/gitHooks/`), and the browser-based **Super User Registration dashboard** (`html/superUserRegistrationDashboard.html`, added v1.3.7 as `exec-dashboard-v4.html`); folder reorganized and local-only tooling consolidated under git-ignored `local/` folders in v1.3.8. See [src/scripts/README.md](../src/scripts/README.md).
- **SharePoint list data & search config**: raw list exports under `src/sharePoint/list/<listName>/local/` (local-only) and a tracked search configuration export at `src/sharePoint/searchConfig/SearchConfiguration.xml`. See [src/sharePoint/README.md](../src/sharePoint/README.md).
- **Analytics**: Power BI reports/templates, SQL assets, and the TMS reporting area. Local TMS PBIX/data files are git-ignored; the flow source and data-lineage documentation are tracked. See [src/analytics/README.md](../src/analytics/README.md).
- **GitHub community files**: PR template, issue templates (including `commit_message-TEMPLATE.md` added in v0.3.4), security policy, contributing guide, Copilot instructions.

## What is intentionally NOT in this repository

- **Export artifacts** such as Solution `.zip` files and Canvas `.msapp` packages.
  - Solution `.zip` exports are stored locally under `dist/` and are git-ignored by design.
  - **Exception:** Canvas `.msapp` packages are force-tracked via `.gitignore` `!*.msapp`, so the current release package (`src/powerApps/.msapp/v1.8.7_578EHRMTrainingApp.msapp`) *is* committed to the repo alongside its unpacked source.
  - For releases, attach exports to a GitHub Release if you need distributable artifacts.
- **Compressed archive files** (`.zip`, `.7z`, `.gz`, `.rar`, `.tar`, etc.) — broadly git-ignored as of v0.3.6 to prevent large binary exports from entering the repo.
  - This includes the legacy-export packages under each flow's `.zip/` folder (for example the Student 1-Week Reminder test-import iterations); only the unpacked source of the packages that were actually imported or re-exported is tracked.
- **Spreadsheet and data list files** (`.csv`, `.xlsx`, `.xls`, `.ods`, `.tsv`, etc.) — broadly git-ignored as of v0.3.6 to prevent PII or sensitive VA data from being committed accidentally. Use `!path/to/file` negation entries in `.gitignore` to selectively expose sanitized public-facing files.
- **Any folder literally named `local/`** — broadly git-ignored as of v0.3.8 (e.g., `assets/local/`, `src/analytics/*/local/`, `src/sharePoint/list/*/local/`), in addition to the extension-based rules above.
- **Configuration, runbooks, and tooling** under `config/` — fully git-ignored as of v0.3.6. **Resolved as of v0.3.8**: the 3 files formerly tracked under `config/` (`ARCHITECTURE.md`, `ALM-RUNBOOK.md`, `alm.ps1`) have been untracked (`git rm --cached -r config/`) and the local folder relocated to `archive/src/config/`.
- **SharePoint sample data** under `src/sharePoint/` — **Resolved as of v0.3.8**: the sanitized CSVs formerly tracked at the old flat paths have been untracked (`git rm --cached -r src/sharePoint/`); only `src/sharePoint/searchConfig/SearchConfiguration.xml` is tracked today.
- **Local-only history snapshots** under `archive/` and local notes under `docs/local/` (git-ignored).
- **Secrets or environment-specific values** — use `config/local/` (git-ignored) and environment variables.
- **IDE caches** (`.vs/` folder removed in v0.2.0 and now git-ignored).

## Current data model (baseline)

The baseline artifacts are driven by SharePoint lists. As of v0.12.2 the reservation schema is materially more training-centric and operationally integrated:

- `Desk Reservations` *(v0.9.26 baseline expansion retained in v0.12.2; still the core persisted training-registration record)*
- `DeskAccessControl`
- `Desks` *(v0.9.26 normalization retained in v0.12.2)*
- `MasterScheduleList` *(bound and active in v0.12.2)*
- `SuperUserList` *(bound and active in v0.12.2)*
- `backupList_DeskReservations` *(bound and used for backup persistence in v0.12.2)*
- `Learning Lab Sessions` *(bound; scoped to `Facility = Hines` in v1.0.12)*
- `MasterScheduleList` *(renamed from the former `schedule/` staging folder)*
- National EHRM **Sandbox** reference lists *(read-only, new in v1.0.12: EHRM Roles, Scenario, Service Line, Learning Lab Sessions/Signups, Scenario Workflows, Learning Labs Library on `vacoehrmioeue/Sandbox`)*

The Canvas app now contains **20 screens** in v1.0.12 (added the printable Power BI `Screen1`; removed the dead Microsoft-template screens `CreateMeeting` and `Screen3`). Some naming still reflects legacy desk/room terminology, but the app is now a training-centric, production system with integrated user management, proxy registration, and national EHRM reference-data dependencies.

### Canvas app access control model (v0.12.2)

The RBAC logic (introduced in v0.8.14 and matured through v1.0.12) is resolved once per session in `App.OnStart` and enforced across navigation/screen access. Access is driven by `DeskAccessControl.AccessLevel_Text`. Valid levels include `ProjectLeader`, `Manager`, `ServiceChief`, `AppAdmin`, `SuperUser`, `User`, `View-Only`, and `AccessDenied`. As of v1.0.12 the **hard-coded impersonation backdoor was removed** (the app uses the real signed-in identity; a controlled proxy path lets a POC register a student). The engine now **intentionally** sets a safe `"User"` baseline for anyone with network access and self-provisions a new access row (6-month window) — resolving the former new-user `AccessDenied` race.

### Connectors & data sources

- **Connectors**: Office 365 Outlook, Office 365 Users, and SharePoint in the Canvas app; v1.8.7 also adds Office 365 Groups, which no formula uses yet (KI-13). *(The unused Microsoft Teams connector was removed from the Canvas app in v1.3.5 — it was a never-wired placeholder.)* Flows: the v1.2.7 TMS flow uses Outlook and SharePoint embedded connections; the class-confirmation reminder flow (v0.2.0) and the new Student 1-Week Reminder flow (v1.4.0, added v1.3.7) use SharePoint, Outlook, and Teams (adaptive-card posts); the unreleased TMS development snapshots additionally use Power BI (dataset refresh/query, goals) and Teams.
- **Data sources**: SharePoint lists (`Desk Reservations`, `DeskAccessControl`, `Desks`, `MasterScheduleList` — with the new v1.3.5 `scenarioDescription_multitext` column, `SuperUserList`, `backupList_DeskReservations`, `Learning Lab Sessions` — active usage being deprecated in favor of `MasterScheduleList`), Outlook actions, O365 Users search/profile/photo actions.
- **Reporting file source**: secured SharePoint `TMS_Reports/TMSProgramCompletion_DetailedReport.csv`, replaced from incoming TMS attachment bytes and consumed by the internal 578 EHRM Training Details Power BI report.

## Release readiness checklist

Before tagging/publishing a release:

1. Ensure `git status` is clean and no ignored/local-only files are staged.
2. Verify `.gitignore` patterns are not accidentally hiding tracked files (lesson from `*_temp*` matching `_TEMPLATE` in v0.2.0).
3. Scan unpacked sources under `src/` for:
   - tenant/environment IDs
   - internal URLs
   - email addresses
   - secrets/tokens
4. Confirm sample SharePoint CSVs are sanitized (no PII).
5. Update the root [CHANGELOG.md](../CHANGELOG.md) and the release drafts under [docs/release-notes/](release-notes/).
6. Export updated `.msapp` / Solution zip to `dist/release/` if you plan to attach assets.

## Next steps / roadmap (high level)

- **Pilot the standalone network self-scheduler** (`src/powershell/standaloneNetworkSelfscheduler/`, component v0.3.0, draft PR #37, not part of a release yet) — built and tested locally (56 self-tests, browser end-to-end). Next: run it on a VA workstation (Windows PowerShell 5.1, listener rights, AppLocker / execution policy), get OIT and Privacy Officer answers, then the test-share pilot that chooses between the two write models. See its `docs/runbooks/v0.3.0_pilotAndAbTestPlan.md` and `docs/research/v0.3.0_openQuestions.md`.
- **Harden the new TMS ingestion flow** — validate the exact report filename/subject, move attachment-dependent parsing inside the CSV branch, format archive timestamps safely, add explicit failure notifications, and decide whether to complete or remove the currently unused parsing branch. Also decide which development-snapshot features (subject filter, archive `.xlsx`, Power BI dataset refresh / goal check-ins, admin Teams alert — see the unreleased v1.3.0 / v1.3.6 snapshots) graduate into the next released TMS flow version.
- **Validate reporting operations** — run edge-case attachment tests, reconcile SharePoint row/header counts to TMS, confirm archive creation/retention, and verify the separately scheduled Power BI refresh.
- Populate `DeskAccessControl` list with correct `AccessLevel_Text` values for all intended users, and decide the unknown-user default (currently `User`, ideally `AccessDenied`) to fully activate the RBAC system.
- **Operate the reminder flows and build trainer approval** — the Student 1-Week Reminder flow (v1.4.0, added v1.3.7) is built and import-tested in test mode: complete go-live (`varTestMode = false`), watch the first live runs, and turn it **Off after the Dec 9, 2026 classes**. The class-confirmation flow (`SendReminders` v0.2.0) is unchanged; the trainer-approval flow is still pending.
- **Harden the Super User Registration dashboard** — vendor PapaParse locally (it is currently loaded from `cdnjs.cloudflare.com`) so `src/scripts/html/superUserRegistrationDashboard.html` also works on restricted or offline networks.
- **Developer-tooling backlog (scripts)** — a local-only planning document (`src/scripts/v1.3.8_enhancementActionPlan.md`, git-ignored) proposes a one-click Canvas app sync script (archive the live source → download the published app → unpack both layouts → Copilot difference analysis), a git-hook installer, a release-readiness preflight, automated script tests, and a fix for the *Canvas: Unpack .msapp to src* VS Code task; each item awaits an approve/decline decision before an agent implements it.
- **Burn down remaining App Checker findings** — `BindingErrorCount` improved to `120` in v0.12.2 but should be reduced further before broad production load.
- ~~Finish reconciling version strings~~ — **done in v0.12.2** (`varRepoVersion`, package label, and manifest description are now aligned at `0.12.2`).
- ~~Persist the Class/Session Picker selections~~ — **done in v0.9.26** (retained in v0.12.2).
- Complete the cancellation workflow — `Button3_9` ("Cancel This") in `MyAppts` is stubbed; the actual `Patch`/delete logic to mark a reservation as cancelled in SharePoint needs to be wired up.
- Continue replacing baseline "desk reservation" terminology with training-booking-centric labels throughout all screens and SharePoint columns.
- Evaluate adding SharePoint column `Active_choice` population on booking creation so the past/active filter works consistently from day one.
- Consider adding a user-facing in-app notification or email confirmation on successful booking cancellation.
- See `docs/local/futureEnhancementIdeas.md` *(local-only; git-ignored)* for the full future improvement backlog.
- Add/expand component-level documentation as flows/app screens evolve.
- Develop user guides under `docs/userGuides/`.
- Evaluate additional Power Automate flows for the training scheduling workflow.

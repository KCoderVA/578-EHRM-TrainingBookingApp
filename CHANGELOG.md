# Changelog

All notable changes to the **578 EHRM Training App** repository are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/), and the project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for the **project-wide release version** (`MAJOR.MINOR.PATCH`).

Component versions (Canvas app, each flow, SharePoint assets, etc.) are tracked in each component README under [src/](src/).

## [Unreleased]

### Added
- New standalone subcomponent `src/powershell/standaloneNetworkSelfscheduler/` (component v0.3.0, pre-alpha): staff double-click a shortcut on the network share, their own PC runs a small loopback watcher, and the Schedule Explorer page registers them with live seats, a waitlist and cancellation (no install, no admin rights, Windows PowerShell 5.1). Seats are derived from an append-only ledger; two write-model variants (soft-lock direct write, primary; inbox + ingest) share identical code apart from one writer file and will be compared in a pilot. Includes developer scripts (initialize, publish with tamper detection, schedule seeding, shortcut, health check, daily backups, CSV exports, workstation readiness, multi-PC stress test), a 56-case self-test suite, ADRs, runbooks and an API reference. Independent of the live app (no existing files changed) and intended to become its own repository.
- New workflow `.github/workflows/standalone-selfscheduler-tests.yml`: runs the subcomponent's self-tests on `windows-latest` under Windows PowerShell 5.1 and PowerShell 7 when files under `src/powershell/standaloneNetworkSelfscheduler/` change.

### Changed
- (Add changes here before the next release.)

### Fixed
- **Seat update workflow:** reconciles stale start-time keys only when class, date, and room identify exactly one catalog session; merges those counts and validates the combined total against capacity. This covers five observed aliases in issues #20–#75, including the later Allergist time mismatch. Ambiguous, unknown, duplicate-input, or over-capacity data still fails validation. GitHub Pages rebuild failures now fail the workflow and leave the issue open; reruns retry the rebuild even after `seats.json` has already been committed.

---

## [1.8.43] - 2026-12-16

> Release type: Feature (Schedule Explorer v9 two-step role picker + redesigned master schedule workbook with counted seats)
>
> **Easier role picking and a safer seat design.** Staff now pick an *area* first and then their exact EHRM role from a short list, so a Mental Health Nurse no longer lands on *Inpatient Nurse* by mistake. The new schedule workbook shows how to count class seats from a registration log instead of adding and subtracting them on many role rows, so 25–50 people submitting at once cannot overwrite each other. The workbook is a design and import template; the canvas app and flows are not changed in this release.

### Added
- **Schedule Explorer v9 (`docs/index.html`) — two-step EHRM role picker:** staff now pick an **area** first (16 areas such as *Nursing*, *Scheduling, Front Desk & Clerks*, *Physicians & Providers*), then their exact EHRM role from a short list grouped by specialty or job family. *Most common* roles (e.g. general MSA, Inpatient Nurse, Mental Health Nurse, Primary Care Provider) come first, each area shows guidance (for example, inpatient psychiatric nurses pick *Mental Health Nurse*, not *Inpatient Nurse*), each role shows a "pick this if" line and the roles with the same classes, and rare one-off roles go in a final *Specialized roles* section. The search box searches every role by name and keyword (e.g. "scheduler", "ICU"). Navigation only: role names, sessions, seats and role-to-class data are unchanged.
- **Role taxonomy data (`src/scripts/python/learningLabExplorer/data/`):** `v1.8.42_roleTopics.csv` (picker areas and guidance), `v1.8.42_roleTaxonomy.csv` (all 199 official roles with area, also-listed areas, job family, specialty, care setting, most-common flag, pick-this-if text, search keywords, consolidation group, recommendation and issue notes, plus computed session/class counts, class list and roles with an identical class list) and `v1.8.42_explorerRoleSessions.csv` (the page's embedded data extracted as one row per role per session, with the taxonomy columns). `.gitignore` now publishes these CSVs (they hold only public role and class names).
- **Redesigned master schedule workbook (`src/sharePoint/list/users_MasterScheduleList/v1.8.42_userMasterScheduleListRedesign.xlsx`), built by the new `src/scripts/python/learningLabExplorer/buildMasterScheduleWorkbook.py` (needs `openpyxl`):** every User_MasterScheduleList row (1,010 role rows, 250 sessions, rebuilt from `docs/index.html`; `--schedule <csv>` keeps every original column and writes to a git-ignored `local/` folder) plus topic, job family, specialty and care-setting columns, a Teams link placeholder, and a list of registered student e-mails. Seats are now **counted, not incremented**: one row per session (`Sessions`, proposed list `User_TrainingSessions`) owns the seat numbers, and `SeatsTaken`/`SeatsAvailable`/`SeatsWaitlisted` are counted from a `Registrations` log (the Desk Reservations rows), with registrations over capacity flagged for the waitlist. The `README` sheet describes the proposed concurrency-safe process for 25–50 users at once: SUBMIT only creates the reservation, and one Power Automate flow running one copy at a time recounts seats, waitlists anyone over capacity and writes the e-mail list. The canvas app and flows are not changed yet.
- **`buildLearningLabExplorer.py` options:** `--from-html` (rebuild from an existing page without the schedule CSVs), `--topics` / `--taxonomy`, `--update-taxonomy` and `--export-sessions`.

### Changed
- **`buildLearningLabExplorer.py` template synced with the hand-edited page:** `docs/index.html` had been edited by hand (dark-mode toggle, VA logo in the top bar, new hero steps and colors), which the next rebuild would have undone. The script's template is now that page, so rebuilds keep those changes.

### Fixed
- **`buildLearningLabExplorer.py`:** default paths now resolve on Linux/macOS as well as Windows.

---

## [1.8.42] - 2026-12-15

> Release type: Feature (Schedule Explorer v8 from colleague feedback + canvas app v1.8.40 → v1.8.42 virtual Microsoft Teams classes)
>
> **Simpler registration page and virtual classes.** Front-line staff found the registration page confusing, so it now works like a shopping site: browse, **Add to My Class List**, then **Proceed to Checkout ↗**, which opens the Training App and clears the list. The page is less busy, shows Central time (CST/CDT) on every time, labels virtual Microsoft Teams classes, adds a **My Active Classes ↗** button, and forgets everything between visits. Through live coauthoring, the canvas app (v1.8.42) labels virtual sessions and tags the reservation, confirmation e-mail and Outlook invite as Microsoft Teams. The tracked `.msapp` / `.unpacked` source is still v1.8.7; the export and unpack are planned for v1.9.0 / v2.0.0.

### Added
- **Schedule Explorer v8 (`docs/index.html`, colleague feedback) — shopping-style registration:** a gold **My Active Classes ↗** button in the top bar opens the Training App home screen, where staff can see or cancel their registrations. Times now carry a **CST/CDT** label (Daylight time from Mar 14, 2027) and the results line says "All times are Central Time". **Virtual classes** (building/room 888 "Virtual" or 999 "Virtual CBOC") show a *Virtual · Teams* pill and "Virtual · Microsoft Teams" as the location. The detail pop-up says the instructor will e-mail the Teams *Join meeting* link before class, or shows the link when `VirtualEvent_TeamsLink_url` is filled in the schedule CSV. A **Location** filter (In person / Virtual) is added to *More filters*.
- **Canvas app (live coauthoring, app v1.8.41 → v1.8.42) — virtual Microsoft Teams classes:** sessions in building/room 888 or 999 (or with *Virtual* in the location) are treated as virtual. The `scrnHtmlRegistration` session card and the `MyAppts` appointment labels show *Virtual class - Microsoft Teams (join link emailed before class)* instead of a room. On SUBMIT the reservation description gets *[VIRTUAL - Microsoft Teams]*, the comments get *VIRTUAL CLASS: Microsoft Teams 'Join meeting' link will be emailed by the instructor before class.*, and the confirmation e-mail's *Training Location* and the Outlook invite location say virtual / Microsoft Teams. When the schedule row's `VirtualEvent_TeamsLink_url` is filled in, the link is used instead of the placeholder text. Room/Building are still saved as 888 (or Virtual CBOC), and no SharePoint columns were added. Snapshots: `src/powerApps/coauthoring/v1.8.42_{App,MyAppts,scrnHtmlRegistration}.pa.yaml` (the v1.8.40 copies of these three moved to the git-ignored archive).
- **User guide is linked from the registration page:** the footer now links to `userGuides/`, which GitHub Pages publishes at <https://kcoderva.github.io/578-EHRM-TrainingBookingApp/userGuides/> (Pages serves the repo's `docs/` folder, so every subfolder of `docs/` is already a public URL — no files had to move).

### Changed
- **Schedule Explorer v8 — "My Class List" replaces "pending list" everywhere** (*Add to My Class List*, *Remove from My Class List*, *View My Class List*, *✓ In My Class List*, *Overlaps My Class List*). Adding a class now **opens My Class List right away**. The list pop-up is a simple cart: no yellow banner, a session count ("2 sessions of 6"), **Keep Browsing For More Classes** and **Proceed to Checkout ↗**. The *What happens at checkout?* explanation is folded away and opens on click. **After checkout the list clears and the page resets** to the empty list with only the role kept, and a short notice says to press SUBMIT in the Training App. The "Step 2 of 2" screen is gone.
- **Schedule Explorer v8 — less clutter:** the four statistics tiles in the header are removed. The always-visible filter bar is now a small box with only **Sort by**, a **Class** dropdown and **More filters**. Search, Date and Time of day are removed. The *More filters* panel is narrower and tighter. The **Phone view** toggle moved to the bottom footer bar. The detail pop-up no longer shows *Classroom seats* or the *One classroom, one instructor* notice, because open seats are checked in the Training App at checkout.
- **Schedule Explorer — every visit starts fresh:** the page no longer saves anything in the browser. Role, My Class List, view and filters are now kept in memory only, so a reload or a new visit always opens the role picker with an empty list. On load the page deletes any old `llRegistration_*` keys from `localStorage`/`sessionStorage` (other sites' keys on `kcoderva.github.io` are untouched). It also resets any form values the browser restored, turns off scroll restoration, strips `?…`/`#…` from the address, adds `autocomplete="off"` and no-cache meta tags, and reloads itself when shown from the Back/Forward cache. Generated by `buildLearningLabExplorer.py`.

### Removed
- **Release drafts and snapshots rotated:** `docs/release-notes/v1.8.40_{commitMessage,pullRequest,releaseNotes}.md` replaced by the `v1.8.42_*` drafts; `src/powerApps/coauthoring/v1.8.40_{App,MyAppts,scrnHtmlRegistration}.pa.yaml` replaced by `v1.8.42_*` (local copies kept in the git-ignored `archive/`).

### Notes
- Release type: Feature. Project release v1.8.40 → **v1.8.42** (v1.8.41 was never released; the repo version now matches the live canvas app).
- Canvas app: **v1.8.42** live (coauthoring). Tracked `.msapp` / `.unpacked` still v1.8.7. Power Automate, SharePoint schema docs, Analytics and `src/solution.xml` unchanged.
- Tested in a browser (local copy of `docs/index.html`): old saved keys deleted while other sites' keys were kept, nothing written after picking a role and adding a class, reload and Back/Forward both reopened the role picker with an empty list. Canvas compile: 0 errors.
- Follow-ups: the user guide (`docs/userGuides/`) still shows the v7.1 wording and screenshots (*pending list*, *Review Selections & Confirm Availability*); test **My Active Classes** and a virtual (888/999) session end to end; GitHub Pages lets browsers cache the page for about 10 minutes, so schedule updates may show up late.

---

## [1.8.40] - 2026-12-15

> Release type: Feature (canvas app v1.8.7 → v1.8.40 through live coauthoring + Schedule Explorer v7.1 + user guide)
>
> **Learning Lab registration hand-off release.** The Training canvas app goes from **v1.8.7** to **v1.8.40** through Canvas Authoring coauthoring sessions. The deep link from the registration page now works end to end. `scrnHtmlRegistration` and `scrnHtmlSuccess` are redesigned, and the final step is clearly marked *NOT SUBMITTED YET*. Seats are now **shared by every role in the same classroom**: a class plus its start time is one room with one instructor. The success screen highlights sessions that were full, the cancel buttons give the seat back on every role row, and the Help screen has an illustrated 14-step tutorial. The registration page becomes **Schedule Explorer v7.1**, and a user guide and a reusable coauthoring agent file are added. **Before tagging:** export the live app from Studio and unpack it (`CLI-UnpackCanvasLayouts.ps1`). Until then, the tracked `.msapp` / `.unpacked` source is still v1.8.7, and `src/powerApps/coauthoring/v1.8.40_*.pa.yaml` holds the reference copies of the changed screens.

### Added
- **Canvas app (app v1.8.38 → v1.8.40, 2026-12-15) — full sessions are hard to miss:** on `scrnHtmlSuccess`, sessions that were not submitted are listed first in `htmlHtmlOkResults` as dark-red cards with white text (*✗ NOT SUBMITTED… You are NOT registered*). A new pop-up (`conHtmlFailPop`, opened by `varHtmlFailPopOpen` once results load) names the failed sessions and offers *Pick a different session* (`btnHtmlFailPopRetry`) or *Close* (`btnHtmlFailPopClose`). `btnHtmlOkRetry` is now a larger red, bold *Pick a different session* button.
- **Canvas app (app v1.8.40) — every cancel gives the seat back to all roles:** *Confirm & Cancel* on `MyAppts` (`btnConfirmDelete_1`) and on `Reservation` (`btnConfirmDelete_2`, `btnConfirmDelete_6`) now update **every** `User_MasterScheduleList` role row of the cancelled class + start time with `Patch(…, ForAll(Filter(…)))`. Taken becomes the larger of the live active count and the rows' highest Taken minus 1, and Available becomes Max − Taken (never below 0). Rows saved one hour off by the old Eastern-time import are matched as a fallback. If the seat update fails, a warning appears, but the cancellation itself is kept. Snapshots: `src/powerApps/coauthoring/v1.8.40_{App,MyAppts,Reservation,scrnHtmlRegistration,scrnHtmlSuccess,ReleaseNotes}.pa.yaml` (personal e-mail addresses replaced with placeholders; the v1.8.34 and v1.8.37 copies moved to the git-ignored archive).
- **Canvas app (app v1.8.37, 2026-12-15) — seat updates that can't skip rows:** SUBMIT now updates the session's `User_MasterScheduleList` role rows with `Patch` over a delegable `Filter` instead of `UpdateIf`, which is not delegable and could miss rows on the 1,000+ row list. *Confirm & Cancel* on `MyAppts` now uses the same rule as SUBMIT: Taken becomes the larger of the real active count and the list's highest Taken minus 1. Each cancel therefore frees exactly one seat, and manual seat holds in the list are kept. Snapshots: `src/powerApps/coauthoring/v1.8.37_{App,MyAppts,scrnHtmlRegistration}.pa.yaml`, superseded by v1.8.40 (third-party e-mails replaced with placeholders; the v1.8.36 copies moved to the git-ignored archive).
- **Canvas app (live coauthoring, app v1.8.35 → v1.8.36, 2026-12-15) — shared classroom seats:** a class + start time is one classroom with one instructor, shared by all roles. `scrnHtmlRegistration` (page-link load, the DEV *Load 6 test sessions* button, and the final SUBMIT check) now counts seats taken as the larger of two numbers: active `Desk Reservations` for that class and start time across all roles, or the highest taken count on the session's `User_MasterScheduleList` role rows (`RoomCapacityTaken_number`, or Max − `RoomCapacityAvailable_number`). Manual seat edits or holds in the list are now respected; before this fix a session the list marked 18/18 full still showed 18 open seats. On `MyAppts`, *Confirm & Cancel* now recounts the active reservations and writes the freed seat to **every** role row of that session in `User_MasterScheduleList`; the old `MasterScheduleList` update is unchanged. The live app had fallen back to `varRepoVersion` 1.8.32 after Studio crashes; it was then 1.8.36.
- **Canvas app (app v1.8.35) — clearer final step:** `btnHtmlSubmit` now reads *SUBMIT n registration request(s) now*. A new amber *NOT SUBMITTED YET* banner (`lblHtmlNotSubmitted`) sits above it. While saving, the spinner (`cmpHtmlRegLoader`) shows *SUBMITTING YOUR REGISTRATION REQUESTS… PLEASE WAIT* until `scrnHtmlSuccess` opens.
- **Learning Lab Schedule Explorer v7.1 (`docs/index.html`):** the wording now separates *choosing* on the page from *submitting* in the app. There are 4 hero steps, a caution about similar or overlapping role names, and *Classroom seats: N in total, shared by all roles* with the list of sharing roles. The builder script now uses `2026.12.11_User_MasterScheduleList.csv` as its default source. The pending list opens automatically after *Add*. The page button now reads *Review Selections & Confirm Availability ↗* with a *Not submitted yet* warning, and after hand-off the page shows *You are not registered yet. Step 2 of 2…*.
- **Canvas app (app v1.8.33 → v1.8.34) — illustrated Help screen:** v1.8.33 regenerated `htmlText_releaseNotes` from this changelog with the new converter. v1.8.34 expands the user tutorial on `ReleaseNotes` to **14 steps** (Welcome, the 12-step registration journey, Questions and help) with a screenshot on each step served from GitHub Pages (`userGuides/images/`), a scrollable step list, and `varRepoVersion` 1.8.34. The images only load after the public mirror (GitHub Pages) is updated.
- **`docs/userGuides/`** — new Learning Lab registration user guide: [`v1.8.33_learningLabRegistrationGuide.md`](docs/userGuides/v1.8.33_learningLabRegistrationGuide.md) (repo), [`index.html`](docs/userGuides/index.html) (GitHub Pages `/userGuides/`), and 13 web-sized screenshots in `docs/userGuides/images/`, walking through role choice, browsing and filtering, class details, the pending list, the hand-off to the app, the agreement, the people pickers, submitting, the success screen, the Teams chatbot confirmation, the 1-week reminder e-mail, the Outlook invite, and *My Reservations*.
- **`assets/images/screenshots/v1.8.33_registrationGuide/`** — the 13 source screenshots (other people's names and e-mail addresses redacted; unredacted originals kept only in the git-ignored `local/originals/` folder).
- **`src/scripts/python/userGuide/buildRegistrationGuide.py`** — generator that holds the guide's step text once and writes the guide markdown, the Pages HTML, the resized images, and the Power Fx `galHelpSteps.Items` / `htmlHelpBody.HtmlText` text for the Help screen (to the git-ignored `tmp/userGuide/`). Rerun it when screenshots or steps change.
- **`.github/agents/canvasCoauthoring.agent.md`** — reusable agent instructions for live canvas coauthoring on the VA / GCC network: new-machine prerequisites (winget, .NET 10 SDK for `dnx`, plugin install), the MCP `connect` / `sync_canvas` / `compile_canvas` order, the edit → push → verify loop, the rules learned from Studio crashes, recovery, and export/unpack. A copy is installed in the maintainer's user-level agent folders so other workspaces can use it.
- **`src/powerApps/coauthoring/v1.8.34_*.pa.yaml`** (superseded by the v1.8.40 snapshots; local archive only) — refreshed reference snapshots of `App`, `scrnHtmlRegistration`, `scrnHtmlSuccess`, and (new) `ReleaseNotes` from the live v1.8.34 app; the v1.8.7 snapshots moved to the git-ignored archive.
- **Canvas app (live coauthoring, app v1.8.9 → v1.8.32) — Help screen tutorial (first version):** the `ReleaseNotes` (Help) screen now shows users a 9-step interactive guide (step list, Back / Next / Start over, *Open the schedule page* link) covering the Learning Lab registration page, the pending list, `scrnHtmlRegistration`, `scrnHtmlSuccess`, the in-app *+NEW* path, and help contacts. Admins still see the release notes and get a *Show user guide* toggle.
- **Canvas app — developer debug panels:** a developer-only (`Kyle.Coder@va.gov`) HTML panel at the bottom of `scrnHtmlRegistration` lists every deep-link parameter, global, and `colHtmlSessions` value. The matching panel on `scrnHtmlSuccess` adds a second column with the new *Desk Reservations* rows and the updated `User_MasterScheduleList` seats taken / available.
- **`src/scripts/pwsh/repoMaintenance/Convert-ChangelogToPowerFxHtml.ps1`** (link labels that contain code spans fixed 2026-12-11) — converts `CHANGELOG.md` into the Power Fx `HtmlText` formula for the Help screen's `htmlText_releaseNotes` control (newest 12 versions by default, `-MaxVersions 0` for all). It writes the formula to `tmp/releaseNotes/`, and can copy it to the clipboard (`-CopyToClipboard`) or patch a synced `.pa.yaml` (`-PaYamlPath`).

### Changed
- **Canvas app — `scrnHtmlRegistration` redesign:** a full-screen agreement pop-up with a loading spinner and timer replaces the always-visible agreement text, so the sessions load in the background. The Employee/Student and Manager/Supervisor details are now badge buttons that open a people-picker pop-up (`Office365Users` search), which updates every target-employee and target-manager variable. Sessions show as horizontal cards, and the action button colours no longer blend into the background.
- **Canvas app — `scrnHtmlSuccess` redesign:** success / error icon and message chosen from the submission results, a summary of any sessions that failed, a loading spinner and timer while the SharePoint results load, and readable navigation buttons.

### Fixed
- **Canvas app — Learning Lab deep link:** sessions picked on the registration page now reach `colHtmlSessions` (parameter parsing in `App.OnStart`), and they match their `User_MasterScheduleList` and *Desk Reservations* rows instead of being skipped as "no longer matches the current schedule". The new User Learning Lab schedule is already in Central time and is no longer shifted an extra hour.
- **Canvas app — `POCSUPERVISOR` pickers:** *Reserved By* defaults to the current user and *Manager* to that user's manager. Both can be searched and changed; changing the employee always refreshes the manager.

### Known issues / follow-ups (found while testing, 2026-12-11 → 2026-12-15)
- The 1-week reminder e-mail (Power Automate flow) shows the class time as raw UTC ISO text (for example `2027-03-09T19:00:00Z - 2027-03-09T13:30:00Z`); it should be formatted in Central time.
- *My Reservations* (`MyAppts`) labels the new User Learning Lab classes as "Super User Learning Lab".
- The developer-only debug panels on `scrnHtmlRegistration` and `scrnHtmlSuccess` (gated to `Kyle.Coder@va.gov`) are still in the app; remove or hide them before production.
- Help screen screenshots are served from GitHub Pages and show a blank image until the public mirror is pushed; HtmlViewer scrolling of the image pages is not yet verified at runtime.
- Power Apps Studio crashed repeatedly right after large coauthoring pushes (big `HtmlText` / image blocks); the server kept every pushed version, but Save / Publish in Studio is still required.
- Multi-day (Day 1 / Day 2) registrations are separate *Desk Reservations* rows, invites, and reminders; cancelling one day in `MyAppts` leaves the other. Proposed: a shared group key column written on submit and a cascade cancel (design only, not built).
- The user guide does not yet include a screenshot of the app's home / landing page.
- **Export deferred:** the live v1.8.40 app is not exported to `src/powerApps/.msapp/` or unpacked to `.unpacked/` in this release; that refreshed `src/powerApps/` source is planned for the next release (v1.9.0 or v2.0.0). Until then the coauthoring snapshots are reference copies only (never pack them).
- Seat counts include every *Active* `Desk Reservations` row; whether denied or not-yet-approved requests should hold a seat is not decided yet.
- The DEV *Load 6 test sessions* / clear buttons (`btnHtmlDevLoad`) on `scrnHtmlRegistration` are developer-only (`Kyle.Coder@va.gov`) and should be removed or hidden with the debug panels before production.

---

## [1.8.7] - 2026-12-11

> Release type: Feature (canvas app re-export v1.3.5 → v1.8.7 + Learning Lab class registration page)
>
> **Canvas re-export and Learning Lab registration release.** The Training canvas app is re-exported from Power Apps Studio as **v1.8.7** (was v1.3.5): Learning Lab deep-link landing screens, `MasterScheduleList` room-capacity tracking with an overbooked guard, a manager-lookup fallback, and new schedule-admin screens (20 → 28 screens). The export ships with **known issues** — `BindingErrorCount` 3 → 153, a capacity update that reads a variable that is never set, and the coauthoring rebuild of the hand-off screens is not in it (see `src/powerApps/v1.8.7_knownIssues.md`). The GitHub Pages site becomes the **Learning Lab class registration page**. A new script works around the `pac canvas unpack` **PA3999 `modernDataGrid`** error, and `release.yml` no longer fails after every release. This entry **replaces the provisional `[1.3.9]` entry** (merged in PR #31, never tagged); its page, script, asset, skill, and workflow items are carried over below, and its canvas claims are corrected against the actual export.

### Added
- **`src/powerApps/.msapp/v1.8.7_578EHRMTrainingApp.msapp`** — new Studio export of the canvas app (replaces `v1.3.5_578EHRMTrainingApp.msapp`), unpacked with `pac canvas unpack --layout SourceCode` (pac 2.12.2) into `src/powerApps/.unpacked/layoutSourceCode/` (new `v1.8.7_578EHRMTrainingApp.msapr` bundle and eight new screen files).
- **Canvas app — Learning Lab deep link:** `App.OnStart` reads the `src=html` URL parameters into `gblHtml*` globals and the `colHtmlSessions` collection (up to 6 sessions); `App.StartScreen` opens the new `scrnHtmlRegistration` screen, which leads to the new `scrnHtmlSuccess` screen. Opening the app normally is unchanged.
- **Canvas app — room capacity:** bookings update `MasterScheduleList` seats taken / available (`btnPatch_masterSchedQTYs`); cancelling in `MyAppts` tries to return the seat; `POCSUPERVISOR` shows an overbooked popup and "ALL CLASSES FULL", hides inactive sessions, and lets one administrator account continue past a full session.
- **Canvas app — new screens:** `ManageSchedule` (add, edit, bulk-add, and paste `MasterScheduleList` rows) plus `ManageSchedule_1`, `Confirm_1`, `Screen2`, `scrn_UserRegistration`, and `MainScreen1` (drafts / duplicates, mostly not on the menu); seven new modern control packages (data grid, attachments, avatar, date picker, link, tab list, toggle); Office 365 Groups connector (unused).
- **`src/powerApps/v1.8.7_diffAnalysis.md`**, **`v1.8.7_changeSummary.md`**, **`v1.8.7_knownIssues.md`** (KI-01 … KI-26), **`v1.8.7_recommendations.md`** (R-01 … R-15) — v1.3.5 → v1.8.7 analysis set, each reconciled against the v1.3.5 documents.
- **`src/scripts/pwsh/powerPlatform/CLI-UnpackCanvasLayouts.ps1`** — unpacks the newest `.msapp` into `layoutSourceCode`, `layoutDefault`, and `layoutExperimental`. For a classic layout that fails with `PA3999: Unable to parse template file modernDataGrid` it removes the duplicate `disabledForFeatureGate` property entries from a temporary copy of `References\Templates.json` and unpacks that copy; the original `.msapp` is never changed and the patched output is review-only (never pack it).
- **`docs/index.html`** — new Learning Lab class registration page (explorer v7), replacing the standalone v5 Learning Lab Schedule Explorer. Employees pick their role in an opening dialog, then filter (search, class, date range, virtual / in person, time of day) and sort the classes offered to that role. A details dialog shows the class description (from the MasterScheduleList export), the workflows the class covers (from the national EHRM Scenario list, when listed), and every session date. *Add this session to my pending list* holds up to 6 sessions (multi-day classes add all of their days, overlapping times are flagged, and only one date per class is kept). *Submit Registration Requests* opens the Training canvas app with the same long-parameter deep link v5 used; a shorter alternate URL contract is included, commented out, directly below it. The pending list and role persist in the browser (localStorage); changing role clears the list. The v5 cart, favorites, .ics, CSV, and print features were removed. The page fills the full screen width (with a *Phone view* toggle), lays the classes out as a week calendar (one column per weekday), and keeps the simple filters on top while a collapsible *More filters* panel on the right adds a week/weekday calendar, a class checklist, rooms, class length, and options, each with live counts. *Show all sessions* clears the role so every class for every role can be browsed (a role is chosen when a session is added). Multi-day classes are signed up for through Day 1 only: Day 2 appears as a "continues from Day 1" card, and adding Day 1 puts every day on the pending list and in the registration link. Adds the Hines VA logo, the Federal EHR cheetah artwork, a help and contact footer (help line, training mailbox, Hines EHRM SharePoint site, Sandbox prerequisites), and a Hines Analytics credit.
- **`src/scripts/python/learningLabExplorer/buildLearningLabExplorer.py`** — standard-library Python generator that reads the schedule CSV exports and writes the self-contained page (data embedded); rerun it whenever the schedule changes (`--schedule`, `--master`, `--scenarios`, `--images`, `--out`, `--copy-to`).
- **`assets/images/learningLabExplorer/`** — web-sized copies of the Hines VA logo, the Federal EHR cheetah artwork, a VA seal favicon, and the Hines Analytics logo, embedded in the page by the generator.
- **`assets/images/logos/Hines Analytics Logo/`** — the full Hines Analytics logo set (18 PNG + 18 SVG).
- **`src/powerApps/coauthoring/`** — reference snapshots (`v1.8.7_App.pa.yaml`, `v1.8.7_scrnHtmlRegistration.pa.yaml`, `v1.8.7_scrnHtmlSuccess.pa.yaml`) of the source edited in the earlier Canvas Authoring coauthoring session, with a README. Only the `App.OnStart` / `StartScreen` changes are in the v1.8.7 export; the rebuilt screens are not (KI-01).

### Changed
- **`docs/index.html`** — the GitHub Pages site now serves the class registration page instead of the v1.3.6 project overview page (the overview page remains in git history). `README.md`, `docs/PROJECT_STATUS.md`, and `src/scripts/README.md` were updated to match. Rebuilt on 2026-12-11 from `2026.12.11_User_MasterScheduleList.csv` (`buildLearningLabExplorer.py --schedule …`): the same 250 sessions, 128 classes, and 199 roles as the 12/08 export; only the page's *schedule updated* date (December 11, 2026) and build stamp change. Its play-URL app ID and deep-link parameters match the v1.8.7 export.
- **`src/powerApps/README.md`** — current release, folder tree (`layoutDefault/` regenerated with the PA3999 workaround), new *Unpacking (and the `PA3999 modernDataGrid` error)* section, *Learning Lab registration hand-off (v1.8.7)* section split into "in the v1.8.7 export" and "pending — not in export", SharePoint import note, component history.
- **`src/powerApps/coauthoring/`** — snapshot files renamed from the mistaken `v1.3.9_` prefix to `v1.8.7_`; headers and README corrected, with an "In the v1.8.7 export?" column and an export-status warning.
- **`src/scripts/README.md`** — documents `CLI-UnpackCanvasLayouts.ps1` (tree, tools table, usage), adds a `powerapps-web.ps1` note (its `package` action must not pack the patched v1.8.7 `layoutDefault/`), and a v1.8.7 history row.
- **`src/solution.xml`** — `<Version>` 1.3.5 → 1.8.7 and the description rewritten for the v1.8.7 canvas app (edited by hand; regenerate with `pac solution export` when root components or connection references change).
- **`.github/skills/{autonomouscanvasappchangerelease,enterprisecanvasappdiffanalysis,enterpriseprepareall,enterprisepreparecommit}/SKILL.md`** — when the next version entry is written, real bullets under `[Unreleased]` (like the fixes below) are moved into it and the placeholder bullets are restored, instead of being left behind as a duplicate.
- **`.github/skills/enterprisepreparerelease/SKILL.md`** — the closing "Next steps" now say that `enterpriseCommitGuide.ps1` publishes the release-notes file as the GitHub Release body; the old text said to attach it to a release created by `release.yml`.
- **`VERSION`** — `1.3.9 → 1.8.7` (the provisional `1.3.9` label is retired); `README.md` badge, current versions, and repository layout, and `docs/PROJECT_STATUS.md` (status summary, known canvas issues, follow-up steps, release-history row) updated to match.
- **Release drafts** — `docs/release-notes/v1.8.7_{commitMessage,pullRequest,releaseNotes}.md` replace the `v1.3.9_*` drafts.
- **`src/powerAutomate/README.md`, `src/analytics/README.md`, `src/sharePoint/README.md`** — "current release" lines updated to v1.8.7 (components unchanged); the SharePoint deferred-schema note now lists the capacity columns the v1.8.7 app uses and points to `v1.8.7_knownIssues.md` KI-16 (the retired `v1.3.5_knownIssues.md` link is gone).
- **`src/powerApps/.unpacked/layoutDefault/`** — regenerated from the v1.8.7 `.msapp` with `CLI-UnpackCanvasLayouts.ps1 -Layout Default` (plain `pac` fails with PA3999); the v1.3.5 classic unpack is kept in the local archive. Review-only: do not `pac canvas pack` it. `layoutExperimental/` is not tracked.
- **`.vscode/tasks.json`, `.vscode/578-EHRM-TrainingSchedulerApp.code-workspace`** — the *Canvas: Unpack .msapp to src* task used flags `pac` no longer accepts (`--source`, `--force`); it now runs `--sources …/.unpacked/layoutSourceCode --layout SourceCode --overwrite`.

### Fixed
- **`.github/workflows/release.yml`** — no longer fails after every release. `enterpriseCommitGuide.ps1` publishes the release (with the hand-written notes) seconds after it pushes the tag, so the workflow's own `gh release create` failed with HTTP 422 "Release.tag_name already exists" (tag runs for v1.3.6, v1.3.7, and v1.3.8). The workflow now checks first and leaves an existing release unchanged, and still passes if the script publishes the release while the job runs; any other failure still fails the run.
- **`.github/workflows/release.yml`** — the job is now skipped on the public github.com mirror, which receives the same tags: the workflow's steps point the GitHub CLI at `va.ghe.com` (`GH_HOST`), so every mirror run failed with HTTP 401 "Bad credentials" (v1.2.7 through v1.3.8). The releases themselves were never affected.

### Removed
- **`src/powerApps/v1.3.5_{changeSummary,diffAnalysis,knownIssues,recommendations}.md`** and **`src/powerApps/.msapp/v1.3.5_578EHRMTrainingApp.msapp`** — moved to the local archive (`archive/src/powerApps/v1.3.x/v1.3.5/`); still in git history.
- **`docs/release-notes/v1.3.9_{commitMessage,pullRequest,releaseNotes}.md`** — superseded by the v1.8.7 drafts; still in git history.

### Notes

- **Release type:** Feature. **Canvas app component:** v1.3.5 → v1.8.7. Flows `AppUserList` v0.1.1, `SendReminders` class-confirmation v0.2.0 and Student 1-Week Reminder v1.4.0 (still in test mode), `CreateBackups` v0.1.0, `parseTMSReportsToSharePoint` v1.0.0; SharePoint v1.0.12 — unchanged.
- **Corrected from the provisional `[1.3.9]` entry:** it said the coauthoring session rebuilt `scrnHtmlRegistration` / `scrnHtmlSuccess`, deleted `Screen2` / `scrn_UserRegistration` / `MainScreen1`, replaced `var_activeReservationsCurrentQTY_number`, and cleared compile errors 143 → 0. **None of that is in the v1.8.7 export**: the exported `scrnHtmlRegistration` is a different 377-control screen, the three screens are still present, the undefined variable is still used, and `BindingErrorCount` is 153. Only `App.OnStart` and `App.StartScreen` match. Confirm in Studio whether the coauthoring edits were ever saved and published, then re-export (R-01).
- **Known issues needing a decision:** KI-01 (coauthoring work missing), KI-02 (153 binding errors), KI-03 / KI-05 (capacity defects — do not rely on `MasterScheduleList` seat counts yet), and KI-08 (a commented test line in `App.OnStart` names a VA employee; it is also in the tracked `.msapp` — remove it before the public mirror sync).
- **App Id:** the `CanvasManifest` App Id changed between v1.3.5 and v1.8.7 (KI-26); the play-URL app ID used by `docs/index.html` matches the export.
- **Archive copies:** HEAD copies of every tracked file edited, renamed, or deleted in this change set (including `docs/index.html` and the `v1.3.9_*` coauthoring snapshots) are in the local, git-ignored `archive/snapshots/2026-12-11/` with an `_ARCHIVE_NOTES.md`; the v1.3.5 canvas package, layouts, and analysis docs are in `archive/src/powerApps/v1.3.x/v1.3.5/`.
- **CI:** `powerplatform-ci.yml` finds the canvas source by `CanvasManifest.json` (classic layout only); with `layoutDefault/` regenerated, its canvas JSON checks keep running (replicated locally: 0 invalid files).
- **Release notes path:** the drafts are flat (`docs/release-notes/v1.8.7_releaseNotes.md`), so `.github/workflows/release.yml` falls back to auto-generated notes; `enterpriseCommitGuide.ps1` then applies the written notes with `gh release edit`.

---
## [1.3.8] - 2026-11-13

> Release type: Maintenance (developer-tooling reorganization and repairs + documentation)
>
> **Scripts and developer-tooling release.** Reorganizes `src/scripts/` into a language-first / purpose-second layout and repairs several developer scripts — most importantly, the tool-shim restore that the VS Code worktree task ran automatically no longer overwrites the whole PowerShell profile, project backups no longer re-zip every earlier backup, and the `pre-commit` hook no longer blocks commits of its own source. It also imports the canvas-app filter helper `CLI-FilterCanvasApps.ps1`, consolidates private tooling under git-ignored `local/` folders, and aligns the release documentation. No Canvas app, Power Automate flow, SharePoint schema, or solution-manifest changes.

### Added

- **`src/scripts/pwsh/powerPlatform/CLI-FilterCanvasApps.ps1`** — imported from the maintainer's sibling workspace (functional code unchanged; help paths and license header adapted): lists every canvas app the signed-in user can see with ~140 Power Platform API columns (App ID, owner, latest commit message, permissions, connectors, …), filterable on any column — for example, it returns the App ID that `pac canvas download --name` needs.

### Changed

- **`src/scripts/` reorganized** language-first / purpose-second: `html/superUserRegistrationDashboard.html` (was `exec-dashboard-v4.html`; content unchanged), `pwsh/devEnvironment/` (`Ensure-DevProfile.ps1`, `Restore-CustomToolShims.ps1`), `pwsh/gitHooks/` (was `src/scripts/hooks/`), `pwsh/powerPlatform/` (`powerapps-web.ps1`, `CLI-FilterCanvasApps.ps1`), `pwsh/repoMaintenance/` (`backupProject.ps1`), and git-ignored `pwsh/local/`, `python/local/` (was `.py/`), and `node/local/` (was `local/.js/`). All scripts now find the repository root by walking up to `VERSION` + `.git`, carry the Apache 2.0 header and comment-based help, and follow the CRLF/LF and encoding conventions documented in the README.
- **`src/scripts/pwsh/devEnvironment/Ensure-DevProfile.ps1`** — now a non-blocking tool check (pwsh, git, gh, pac, python, node, 7z, code, copilot) that never prompts and always exits 0 (it runs automatically from the VS Code worktree task, including agent sessions); it loads the profile only when dot-sourced into a `-NoProfile` session, and the shim restore is opt-in (`-RestoreShims`).
- **`src/scripts/pwsh/devEnvironment/Restore-CustomToolShims.ps1`** — now maintains a delimited, script-managed block of **alias** shims (`Set-Alias -Name <tool> -Value "<path>"`) for installed-but-unresolvable tools (legacy user-scope and WinGet locations), converting function-style lines left in the block by earlier versions on the next run; it never touches the rest of the profile, skips tools the profile already defines, backs up before writing, supports `-WhatIf` / `-Remove`, and pauses only when double-clicked.
- **`src/scripts/pwsh/powerPlatform/powerapps-web.ps1`** — repository-root anchored (no longer depends on the current directory), reports both unpacked layouts and every `.msapp`, detects the `pac` version reliably, and mentions `pac canvas download` in the workflow help.
- **`src/scripts/pwsh/gitHooks/pre-commit.ps1`, `pre-push.ps1`** — license headers, the install wrapper for the new path, and `--no-verify` notes added; `pre-push` documents why the CHANGELOG/VERSION warning is expected between releases.
- **`src/scripts/README.md`** — rewritten for the new layout: conventions, every tracked and local-only tool, verified behaviors, related scripts that live elsewhere by design, the archive of the reorganization, and component history.
- **`.gitignore`** — ignores developer planning documents named `/src/scripts/*_enhancementActionPlan.md` (local working notes for future agent sessions) and notes that local Python tooling now lives under `src/scripts/python/local/` (the legacy `/src/scripts/.py/` rule is kept as a safety net).
- **References updated for the new paths** — `.vscode/tasks.json` (*Setup: Ensure dev profile & tool shims* and *Power Apps: Status overview*), `.github/copilot-instructions.md` (dot-source guidance for `Ensure-DevProfile.ps1`), and `src/analytics/README.md` (status → v1.3.8 and the dashboard's new path).
- **`VERSION`** — advanced `1.3.7 → 1.3.8`.
- **`README.md`** — release badge and current versions → v1.3.8 (unchanged components marked *unchanged in v1.3.8*); new **License: Apache 2.0** and **GitHub Pages** (VA GitHub Enterprise Pages live demo) badges; *Scripts & tools* bullet rewritten for the new layout; the local-only list now names `local/` folders and planning documents.
- **`docs/PROJECT_STATUS.md`** — v1.3.8 status summary (with post-release actions for maintainers) and release-history row; v1.3.7 moved to *Previous release*; scripts description and the developer-tooling roadmap item refreshed; the roadmap's link to the local-only `docs/local/futureEnhancementIdeas.md` backlog (dead on the public mirror) is now plain text.
- **`docs/index.html`** — project overview page refreshed for v1.3.8: version strings and footer, release bar, release count (26) and releases-per-month chart, tracked-file statistics (595) and composition chart, new *What's New in v1.3.8* section, scripts row and repository tree, timeline, and a developer-tooling roadmap item.
- **Release drafts** — rotated `v1.3.7_* → v1.3.8_*` (`docs/release-notes/v1.3.8_{commitMessage,pullRequest,releaseNotes}.md`).

### Fixed

- **`src/scripts/pwsh/devEnvironment/Restore-CustomToolShims.ps1`** — no longer **overwrites the entire PowerShell profile** with a fixed block whose hard-coded tool paths no longer exist (it previously ran automatically through `Ensure-DevProfile.ps1` on every worktree creation and ended in a blocking `Read-Host`). Its shims were also wrapper functions (`function 7z { & "…\7za.exe" $Args }`); a wrapper passes a comma list such as `--json number,state,isDraft` on as separate arguments, so the tool rejects them ("unknown arguments"). Shims are now aliases, which pass arguments through unchanged.
- **`src/scripts/pwsh/repoMaintenance/backupProject.ps1`** — `archive/backup/` is now excluded (every backup used to re-zip all earlier backups); `archive/backup/` is created before the move (a missing folder used to turn the zip into a file named `backup`); the unreachable "move a zip that was never created" branch is gone; hidden files are included explicitly; unreadable files are skipped and listed; new `-DryRun` and `-DelaySeconds`; exit code 0/1.
- **`src/scripts/pwsh/gitHooks/pre-commit.ps1`** — no longer blocks commits of its own source (a comment ended in the very pattern the hook scans for).
- **Enterprise skills' front matter** — the `description:` values of `.github/skills/{enterprisecanvasappdiffanalysis,enterpriseprepareall,enterprisepreparecommit,enterprisepreparepr,enterprisepreparerelease}/SKILL.md` are now quoted; each contains `: ` sequences (for example "Use when: …") that strict YAML parsers reject in an unquoted value.
- **`.github/skills/enterprisepreparepr/SKILL.md`** — a checklist example pointed at the pre-v0.3.7 path `src/scripts/pwsh/enterpriseCommitGuide.ps1`; it now names `docs/release-notes/releaseTemplates/enterpriseCommitGuide.ps1`.

### Removed

- **`src/scripts/hooks/`, the root-level `src/scripts/pwsh/*.ps1` files, and `src/scripts/exec-dashboard-v4.html`** — moved to the new layout (see *Changed*); no tracked tool was dropped.

### Notes

- **Component versions:** all unchanged — Canvas app v1.3.5; flows `AppUserList` v0.1.1, `SendReminders` class-confirmation v0.2.0 and Student 1-Week Reminder v1.4.0 (still in test mode), `CreateBackups` v0.1.0, `parseTMSReportsToSharePoint` v1.0.0; SharePoint v1.0.12; `src/solution.xml` v1.3.5. Tracked `src/scripts/` tools keep stable, unprefixed file names; their history lives in `src/scripts/README.md`.
- **Moved paths (maintainers):** `src/scripts/hooks/*.ps1` → `src/scripts/pwsh/gitHooks/`; `src/scripts/pwsh/{Ensure-DevProfile,Restore-CustomToolShims}.ps1` → `pwsh/devEnvironment/`; `powerapps-web.ps1` → `pwsh/powerPlatform/`; `backupProject.ps1` → `pwsh/repoMaintenance/`; `exec-dashboard-v4.html` → `html/superUserRegistrationDashboard.html`. Re-point any installed `.git/hooks` wrappers and desktop shortcuts.
- **Local-only work (maintainer workspace, git-ignored, not part of this release):** the canvas-diff pipeline `src/scripts/pwsh/local/canvasDiff/` (migrated from hard-coded scratch scripts in `tmp/canvasDiff_v1.3.5/`, parameterized, and regression-tested against the original v1.3.5 outputs); `src/scripts/python/local/tmsAnalytics/tmsEhrmDailySummary.py` (TMS daily completion summary, promoted from `v0_automatedPythonScript.py`); fixes to `createArchivalApp.ps1` (wrong repository root), `exportSuperUserListData.ps1` (*Desk Reservations* read from the parent site instead of the `578_EHRM_TrainingApp` subsite), and `Backup-VSCodeToOneDrive.ps1` (generated restore script now UTF-8 with BOM for Windows PowerShell 5.1); duplicate and superseded local script versions retired to `archive/src/scripts/v1.3.x/v1.3.7/` (byte-identical `v1_`/`v2_` copies, the `v1`–`v4` TMS-summary predecessors, three copies of the CSV-dashboard script, an unfinished canvas-download draft, an older dashboard copy, and two duplicate 44 MB TMS CSV exports — none of them were ever tracked); and a 17-item scripts enhancement plan (`src/scripts/v1.3.8_enhancementActionPlan.md`) kept for future agent sessions.
- **Known issue (not fixed in this release):** the VS Code task *Canvas: Unpack .msapp to src* passes `--source` and `--force`, which `pac` 2.12 rejects (valid flags: `--sources`, `--overwrite`), and it targets the pre-dual-layout `src/powerApps/.unpacked` root. Until it is fixed, unpack manually: `pac canvas unpack --msapp <file> --sources src/powerApps/.unpacked/layoutDefault`, then the same command with `--sources src/powerApps/.unpacked/layoutSourceCode --layout SourceCode`.
- **Release notes path:** as for v1.3.5–v1.3.7, the drafts are flat (`docs/release-notes/v1.3.8_releaseNotes.md`), so `.github/workflows/release.yml` falls back to auto-generated notes; `enterpriseCommitGuide.ps1` then applies the written notes with `gh release edit`.
- **Release script (local-only):** the first v1.3.8 run of `docs/release-notes/releaseTemplates/enterpriseCommitGuide.ps1` stopped in Phase 1 because a `gh` wrapper function in the maintainer's PowerShell profile (`function gh { & "…\gh.exe" @Args }`) split `--json number,state,isDraft` into separate arguments. The script now calls the `gh` executable directly and quotes its `--json` field lists. If your profile wraps tools in functions, see *Dev environment* in `src/scripts/README.md`.

---

## [1.3.7] - 2026-11-12

> Release type: Feature (new Student 1-Week Reminder flow + documentation catch-up)
>
> **Power Automate reminder release.** Adds the **Student 1-Week Reminder** flow (component v1.4.0): every day at 7:00 a.m. Central it reads the `Desk Reservations` list, finds active registrations whose class starts within the next 7 days and that have not been reminded yet, and sends each student a branded email plus a Microsoft Teams adaptive card (copying the manager when a valid `@va.gov` address is on file), then stamps the reservation so the student is never reminded twice. The flow ships in **test mode** (everything routes to the developer, no CC) and must be switched live deliberately. This release also stages two unreleased development snapshots of the TMS e-mail ingestion flow, a reusable browser-based **Super User Registration dashboard**, and a repository-wide documentation catch-up. No Canvas app, SharePoint schema, or solution-manifest changes.

### Added

- **`src/powerAutomate/SendReminders/v1.4.0_testImportable-SendEmailReminders/`** — the **Student 1-Week Reminder** flow, component **v1.4.0** (a *separate, additional* flow alongside the v0.2.0 class-confirmation flow):
  - **`.unpacked/`** — importable legacy-package source (package label `v1.0.0_…Student1WeekReminder`, created 2026-10-20).
  - **`.unpackedExported/`** — re-export taken after the package was imported into the environment (runtime flow ID `f1be2231-a62d-4547-a6f0-60205134e7a3`, package asset folder `6699ddbf-…`, label `v1.4.0_578EHRMTrainingApp_Student1WeekReminder`, trigger renamed `trigger_Recurrence(Daily)` in the designer).
  - **`(test)v1.4.0_578EHRMTrainingApp_SendEmailReminders.json`** — blank skeleton flow definition (a single `Compose` action) from the legacy-package import-path testing.
  - **Behavior:** `Recurrence` daily 07:00 `Central Standard Time` → `Get_items` (`Desk Reservations`, up to 5,000 rows) → `Filter_array` (`Active_choice` = true, `DeskText` present, `reminderStudent1wPreClass_text` blank, class start within the next 168 h) → `Apply_to_each` (concurrency 1): Central class date/time, manager-CC guard (`@va.gov` only), To/CC routing, HTML body, **Outlook** email, **Teams** adaptive card (posted as *Flow bot*), then a **SharePoint** `Update_item` that writes the `reminderStudent1wPreClass_text` stamp **only after the email succeeds**.
  - **Test mode:** `varTestMode` (exported as `true`) routes every message to `varTestRecipient` with no CC; set it to `false` at go-live. The `Update_item` stamp is **not** gated by test mode, so test runs still stamp the reservations they touch — clear `reminderStudent1wPreClass_text` on those rows before going live or those students will be skipped. A daily recurrence (instead of per-item delays) avoids Power Automate's 30-day single-run cap for classes booked weeks in advance. Intended to be turned **Off after the Dec 9, 2026 classes**.
- **`SendReminders/v1_tempDraft(…).md` and `v2_tempDraft(…).md`** — step-by-step build guide (v1) and final consolidated build sheet (v2: filter expressions, Teams card JSON, connection maps, post-import checklist) that the flow was built from.
- **`SendReminders/v1.0.12_composeHTMLReminderEmail.html`** — source of the HTML reminder-email design (event details, final prerequisite check, help/contact block).
- **`src/powerAutomate/parseTMSReportsToSharePoint/v1.3.0_…` and `v1.3.6_…SaveAttatchedCSV/.unpacked/`** — two **unreleased development snapshots** of the TMS e-mail ingestion flow (display name `578EHRMTrainingApp_onEmailFromTMSReport-SaveAttatchedCSV`): v1.3.0 (subject-filtered trigger, CSV update, archive CSV + archive `.xlsx`) and v1.3.6 (a `TESTING_CONTAINER` condition that runs the newest iteration, v6, for normal e-mails and keeps iterations v1–v5 in its else branch; the iterations add an Office Script step, row processing with a Filter array step, Power BI dataset refreshes / queries / goal check-ins, and Teams chat posts; the trigger has no subject filter). The released flow remains v1.0.0.
- **`src/scripts/exec-dashboard-v4.html`** — reusable **Super User Registration dashboard**: load the *Desk Reservations* and *SuperUserList* SharePoint CSV exports (drag-and-drop, auto-detected column mapping), see registered vs. not-registered Super Users with KPI tiles and bars, and generate per-person or bulk `mailto:` reminder emails. Runs entirely in the browser (no data is uploaded) but loads PapaParse from a CDN, so it needs internet access.
- **`src/scripts/README.md`** — new README documenting the scripts folder (git hooks, PowerShell helpers, dashboard).

### Changed

- **`VERSION`** — advanced `1.3.6 → 1.3.7`.
- **`README.md`** — release badge and current versions → v1.3.7; the Power Automate bullet now lists five flows including the Student 1-Week Reminder flow; new *Scripts & tools* bullet and documentation links.
- **`docs/PROJECT_STATUS.md`** — v1.3.7 status summary and release-history row; v1.3.6 moved to *Previous release*; repository-contents, *not in repository*, connectors, and roadmap sections refreshed (stale reminder-flow and TMS bullets replaced).
- **`docs/index.html`** — project overview page refreshed for v1.3.7 (version strings, five-flow count, release count, repository statistics, new *What's New in v1.3.7* section, flow ecosystem table, component inventory, data-flow diagram, timeline, roadmap, footer).
- **`src/powerAutomate/README.md`** — now covers five flows: new reminder-flow row, data-flow diagram line, and component-versions table.
- **`src/powerAutomate/SendReminders/README.md`** — restructured as a two-flow README (Flow A: class-confirmation v0.2.0; Flow B: Student 1-Week Reminder v1.4.0 with trigger, filter logic, per-item actions, test mode, go-live steps, and artifacts).
- **`src/powerAutomate/parseTMSReportsToSharePoint/README.md`** — documents the unreleased v1.3.0 / v1.3.6 development snapshots and the extra Power BI / Teams connectors they use.
- **`src/analytics/README.md`** — status banner updated to v1.3.7 and pointer to the new dashboard.
- **Release drafts** — rotated `v1.3.6_* → v1.3.7_*` (`docs/release-notes/v1.3.7_{commitMessage,pullRequest,releaseNotes}.md`).

### Fixed

- **`SendReminders/README.md`** — removed the reference to a non-existent `adaptiveCards/` folder (the Teams card is embedded inline in each flow definition).
- **Stale text and statistics** — `docs/index.html` and `docs/PROJECT_STATUS.md` no longer say "4 flows", "validate reminder wiring", or quote the old repository file counts.
- **Power Platform CI checkout** — `.github/workflows/powerplatform-ci.yml` now runs `git config --system core.longpaths true` before `actions/checkout`, so the Windows runner no longer fails with "Filename too long" on the TMS snapshot `.unpacked` paths.

### Notes

- **Component versions:** Canvas app **v1.3.5** (unchanged); flows `AppUserList` v0.1.1, `SendReminders` class-confirmation flow v0.2.0, `CreateBackups` v0.1.0, `parseTMSReportsToSharePoint` v1.0.0 (all unchanged); **new:** Student 1-Week Reminder flow **v1.4.0**; SharePoint v1.0.12 (unchanged); `src/solution.xml` stays v1.3.5 (regenerated only by `pac solution export`; the new flow is a legacy-package export, not yet solution-aware).
- **Version labels:** the `v1.4.0_*` names on the reminder-flow files are *component / test-package* labels, not the project release version (v1.3.7).
- **Post-import actions for the Student 1-Week Reminder flow:** (1) import the legacy package (choose **Create as new** for the flow so the v0.2.0 class-confirmation flow is not replaced) and map the SharePoint, Office 365 Outlook, and Teams connections; (2) confirm the internal column names `Check_x0020_Out_x0020_To` / `Check_x0020_Out_x0020_From` and the `reminderStudent1wPreClass_text` stamp column in your list; (3) keep `varTestMode = true` and run **Test → Manually** (test runs still write the stamp on every qualifying reservation); (4) **clear `reminderStudent1wPreClass_text` on the reservations stamped during testing**, then set `varTestMode = false`, save, and leave the flow On; (5) turn it Off after Dec 9, 2026.
- The dashboard loads PapaParse 5.4.1 from `cdnjs.cloudflare.com`, so it is **not** offline-safe on restricted networks.
- The TMS v1.3.0 / v1.3.6 snapshots are development iterations only — they are not part of any release. The v1.3.6 export has no trigger subject filter and references tenant-specific Power BI workspace, dataset, scorecard and goal identifiers, so it needs re-binding and review before it could ship.
- **Long file paths (Windows):** the TMS v1.3.0 / v1.3.6 snapshot folders hold the longest paths in the repository (about 200 characters from the repository root). If a clone or checkout fails with "Filename too long", run `git config --global core.longpaths true` or clone into a shorter folder.

---

## [1.3.6] - 2026-10-07

> **Documentation release — GitHub Pages project overview.** Adds a self-contained, graphical `docs/index.html` landing page that presents the solution to two audiences: VA executives evaluating adoption at their facility (executive summary, KPI tiles, charts, value cards, screenshots) and the developers/analysts who would perform the import (architecture, component inventory, data model, flows, connectors, step-by-step import QuickStart, ALM/CI, known issues, roadmap). No Canvas app, flow, SharePoint, or analytics source changes.

### Added

- **`docs/index.html`** — GitHub Pages project overview, organized into three collapsible chapters (Executive Overview; Technical Implementation Guide; Roadmap, Governance & Evaluation) with a generated side navigation, high-contrast toggle, mobile drawer, and print/PDF mode. Includes 8 KPI tiles, 4 pure-CSS charts (App Checker binding errors by release 329 → 3, releases per month, repository composition, solution footprint), a 6-image screenshot gallery, and tables for the 20-screen inventory, 8-tier RBAC, SharePoint data model, 4 flows, and connectors. Self-contained (no external JS/CSS/CDN); images and repo links resolve to the public mirror (`github.com/KCoderVA/578-EHRM-TrainingBookingApp`) so the page works when Pages serves only `/docs`.
- **`docs/.nojekyll`** — empty marker so GitHub Pages serves `/docs` as static files (skips Jekyll/Liquid processing of Markdown that contains `{{…}}` template placeholders).

### Changed

- **`VERSION`** — advanced `1.3.5 → 1.3.6`.
- **`README.md`** — release badge and current versions → v1.3.6; added the project overview page to the Documentation section.
- **`docs/PROJECT_STATUS.md`** — v1.3.6 status summary and release-history row; overview page listed under repository contents.
- **Release drafts** — rotated `v1.3.5_* → v1.3.6_*` (`docs/release-notes/v1.3.6_{commitMessage,pullRequest,releaseNotes}.md`).

### Fixed

- **Dead documentation links** — references to git-ignored/archived targets in `src/powerApps/README.md`, `src/powerApps/v1.3.5_diffAnalysis.md`, `src/sharePoint/v1.0.12_differenceAnalysis.md`, and `.github/CONTRIBUTING.md` (`archive/`, `config/`) are now plain local-only text instead of broken links.

### Notes

- Release type: Patch (documentation only).
- Component versions unchanged: Canvas app v1.3.5; flows `AppUserList` v0.1.1, `SendReminders` v0.2.0, `CreateBackups` v0.1.0, `parseTMSReportsToSharePoint` v1.0.0; SharePoint v1.0.12; `src/solution.xml` stays v1.3.5 (no solution components changed).
- **Post-merge action:** enable GitHub Pages on the public mirror (*Settings → Pages → Deploy from a branch → `main` / `/docs`*); expected URL `https://kcoderva.github.io/578-EHRM-TrainingBookingApp/`.

---

## [1.3.5] - 2026-09-29

> **Canvas-app data-source-modernization & reliability release.** Canvas app v1.1.20 → v1.3.5: supervisor scheduling re-based from the national `Learning Lab Sessions` list onto the app-owned `MasterScheduleList` (new `scenarioDescription_multitext` column + in-app back-fill); the `Success`-screen binding errors were fixed (`BindingErrorCount` 24 → 3, closing v1.1.20 KI-02); `ManageUsers` gained rich Entra/Graph profile + manager-chain capture; the unused Microsoft Teams connector was removed (KI-03); the `Screen1` Power BI dashboard was re-pointed & re-enabled; and the classic → modern control migration completed app-wide. Project `VERSION` advances `1.2.8 → 1.3.5` to align with the Canvas component (the interim 1.2.8 bump was never released).

### Added

- **`src/powerApps/README.md`** — created; Canvas-app v1.3.5 component overview + import guide.
- **`src/powerApps/v1.3.5_diffAnalysis.md`, `v1.3.5_changeSummary.md`, `v1.3.5_knownIssues.md`, `v1.3.5_recommendations.md`** — full v1.1.20 → v1.3.5 Canvas-app analysis set (with v1.1.20 known-issue reconciliation).
- **`MasterScheduleList.scenarioDescription_multitext`** — new multi-line SharePoint column, populated in-app by the new `POCSUPERVISOR` `btn_patchMasterScheduleList_scenarioDescription_multitext` button.
- **`ManageUsers` Entra/Graph capture** — department, job title, hire date, network account, full address, and manager chain + photo via `Office365Users.UserProfileV2` / `ManagerV2`, plus approver identity (writes existing `DeskAccessControl` columns).

### Changed

- **`VERSION`** — advanced `1.2.8 → 1.3.5`.
- **Canvas app `POCSUPERVISOR`** — role/scenario/date-time pickers re-based from `Learning Lab Sessions` onto `MasterScheduleList` (`RoleName_text` / `ScenarioName_text` / `TrainingCombinedDateTime_text` / `LocationCombined_text` + `sessionActive_text` filter); people-picker moved to live `Office365Users` Graph search.
- **Canvas app `App.OnStart`** — `varRepoVersion` `"1.1.20" → "1.3.5"`; impersonation gate hardened to `Lower(User().Email) = "kyle.coder@va.gov"`.
- **Canvas app `Screen1`** — Power BI embed re-pointed (new workspace/dashboard/tile IDs) and re-enabled.
- **Canvas app `chkWeekDays`** — recurrence `maxOccurrence` cap logic refined.
- **App-wide modernization** — classic glyph icons → modern `icon`; printable/phone screen layout templates flattened; legacy `group` control retired; modern-control default-property serialization; `ZIndex` renumbering.
- **`src/solution.xml`** — `<Version>` `1.2.7 → 1.3.5` and description updated for v1.3.5.
- **Project documentation** — updated root `README.md`, `docs/PROJECT_STATUS.md` (status, component versions, release history, connector list), and `src/sharePoint/README.md` (deferred-schema follow-up → KI-08). Release drafts repurposed `v1.2.8_* → v1.3.5_*`.

### Fixed

- **Canvas app `Success` screen** — status-summary rewritten to the tier-flag model (`varDetailedListPatchOK` / `varFallbackOK` / `varSimpleListPatchOK` / `varEmailOK`; SuperUser line gated by `user_IsSuperUser`); `CanvasManifest.BindingErrorCount` **24 → 3**, clearing the App-Checker type-equality error class (closes v1.1.20 KI-02).
- **Canvas app `DebuggingScreen`** — two cards re-pointed `Description_multilineText → Description_multilinePlainText` (binding correction).
- **Canvas app `Dashboard`** — removed a `Refresh('Learning Lab Sessions')` call for the deprecated list.

### Removed

- **Microsoft Teams connector** — removed the unused connection, `DataSources/MicrosoftTeams.json`, and `pkgs/Wadl/MicrosoftTeams.xml` (never wired; closes v1.1.20 KI-03).

### Notes

- Release type: Feature / Minor (Canvas app).
- Canvas app component: v1.1.20 → v1.3.5; Power Platform solution `src/solution.xml` → v1.3.5.
- **Admin prerequisites:** ensure the live `MasterScheduleList` has `scenarioDescription_multitext` + the `_text` scheduling columns; ensure the new `Screen1` Power BI report is shared with app users; re-extract the SharePoint schema into `src/sharePoint/` (KI-08).
- **Carried/open items:** 3 residual binding errors (KI-01); accessibility App-Checker findings grew from the modern-control migration (KI-02); debug tier still writes `"DEBUG …"` rows to production (KI-09); `Screen1` still unlinked from the menu (KI-11); `MyAppts` self-cancellation still not implemented (KI-12); remove the commented impersonation-test email from `App.OnStart` before publishing (KI-03).

---

## [1.2.7] - 2026-09-16

> **Automated TMS reporting integration.** Adds an Outlook-triggered Power Automate flow that publishes the recurring TMS Program Completion Detail CSV to a stable SharePoint path used by the internal 578 EHRM Training Details Power BI report, while retaining dated archive copies.

### Added

- **`src/powerAutomate/parseTMSReportsToSharePoint/`** — new `578EHRMTrainingApp_parseTMSReport-updateSharePointCSV` cloud-flow export (component v1.0.0; runtime flow `0ca17aa8-4878-4862-8791-49361c71719b`).
- **TMS email ingestion** — watches for attachment-bearing messages from the configured TMS reporting sender, retrieves lowercase `.csv` attachments, overwrites `TMSProgramCompletion_DetailedReport.csv` in the secured SharePoint document library, and attempts to create a dated archive copy.
- **Flow documentation** — added a component `README.md` and `v1.2.7_flowAnalysis.md` covering the trigger, connectors, action tree, SharePoint/Power BI contract, security, deployment, tests, and prioritized hardening findings.

### Changed

- **`VERSION`** — advanced `1.2.6 → 1.2.7`.
- **Power Automate inventory** — expanded from three to four flows and documented the new reporting data path.
- **Analytics documentation** — documented `578 EHRM Training Details Reports.pbix` and its canonical SharePoint CSV source.
- **`src/solution.xml`** — advanced to v1.2.7 and added the reporting integration to the solution description; the flow root component remains pending a solution-aware export because the legacy package does not expose its Dataverse `schemaName`.
- **Project documentation and release artifacts** — updated `README.md`, `docs/PROJECT_STATUS.md`, and all three v1.2.7 commit/PR/release documents.

### Notes

- The canonical SharePoint file is a byte-for-byte copy of the attachment. The exported Compose/Select branch inspects rows and extracts `Program ID`, but its outputs are not persisted and do not feed Power BI.
- Power BI refresh remains separately scheduled; the flow does not invoke dataset refresh.
- Pre-production hardening should add exact report-name/subject validation, move attachment-dependent parsing inside the CSV branch, use a SharePoint-safe archive timestamp, and add explicit failure alerts.

---

## [1.2.6] - 2026-09-11

> **Canvas coauthoring automation proof-of-concept release.** The live `DebuggingScreen` height formula was updated through the connected Canvas Authoring session, the active app version advanced from v1.2.4 to v1.2.6 to align with the latest concurrent project version, and the repository's autonomous Canvas release prompt was revised to use verified coauthoring propagation rather than requiring separate save/publish tools.

### Added

- **`.github/prompts/autonomousCanvasAppChangeRelease.prompt.md`** — added an end-to-end Copilot workflow for interpreting a plain-language Canvas change, synchronizing and updating the connected app, incrementing semantic versions, preparing release documentation, running `enterpriseCommitGuide.ps1`, and verifying the VA GitHub Enterprise release.

### Changed

- **Canvas app `DebuggingScreen.Height`** — changed the screen formula from `App.Height` to `App.Height + 1` as a controlled live-coauthoring proof of concept.
- **Canvas app `App.OnStart`** — advanced the active `varRepoVersion` assignment from `"1.2.4"` to `"1.2.6"` to match the latest project version selected during the release.
- **`VERSION`** — advanced the project release version from `1.1.20` to `1.2.6` to align repository release documentation with the connected Canvas app.
- **`README.md`** — updated the release badge and current-version summary to v1.2.6.
- **Autonomous Canvas release protocol** — now verifies a live change through `sync_canvas` → YAML edit → `compile_canvas` → fresh `sync_canvas`, then delegates branch, commit, PR, merge, tag, release, archival, and mirror operations to the existing enterprise release script.

### Notes

- A fresh coauthoring sync confirmed both `DebuggingScreen.Height = App.Height + 1` and `varRepoVersion = "1.2.6"` after compilation.
- Canvas validation remained at the unchanged baseline of 15 errors and 119 warnings; none referenced `DebuggingScreen.Height` or `varRepoVersion`.
- Existing app-checker and accessibility findings remain outside this focused proof-of-concept release.

---

## [1.1.20] - 2026-09-11

> **Significant Canvas-app reliability & usability release.** Canvas app v1.0.12 → v1.1.20 (internally consistent: `varRepoVersion`, `AppDescription`, and the `.zip` all read `1.1.20`). Project `VERSION` advances `1.0.13 → 1.1.20` to match the Canvas app (the interim 1.0.13 release-note stubs were never shipped). Full technical detail in the `src/powerApps/v1.1.20_*.md` analysis set.

### Added

- **`src/powerApps/v1.1.20_diffAnalysis.md`, `v1.1.20_changeSummary.md`, `v1.1.20_knownIssues.md`, `v1.1.20_recommendations.md`** — full v1.0.12 → v1.1.20 Canvas-app analysis set.
- **Canvas app `Confirm`** — new `timer_selectBtnsThenNavigate` timer that verifies calendar/reservation/SuperUser/email success (`varAllOK`) before `Navigate(Success)`; new `btnPatch_debugSimplified` last-resort tier; per-submission `varSubmissionID` (GUID).
- **Canvas app `ReleaseNotes` (Help)** — new `htmlText_userGuide` (10-step end-user Quick-Start guide) and `htmlText_releaseNotes` (admin full-changelog view), shown mutually exclusively based on `user_isAdmin`.
- **Canvas app `Screen1`** — experimental (menu-unlinked) `Learning Lab Sessions` vs `MasterScheduleList` browse galleries (the Power BI tile is hidden).
- **Canvas app data source** — references a new `MasterScheduleList.sessionActive_text` value (active-session flag consumed by the class picker; SharePoint list-schema extraction deferred to a future patch — see Notes).
- **Connector** — a Microsoft Teams connection was added to the app as an intentional placeholder *(not yet wired to any formula; removed from `src/solution.xml` — see Notes)*.
- **`src/powerApps/.local/`** — developer-only proposed-updates + future-enhancements roadmap *(git-ignored)*.
- **`.github/dependabot.yml`** — weekly `github-actions` dependency updates for the pinned workflow actions.
- **`README.md`** — banner image, a Contents table of contents, and an architecture-at-a-glance note; **`CHANGELOG.md`** — Keep-a-Changelog version compare links.

### Changed

- **`VERSION`** — `1.0.13 → 1.1.20`.
- **Canvas app `Confirm`** — `btnSubmit` refactored from a monolithic inline submit into a `Select()`-chaining orchestrator; reservation writes reorganized into a tiered fallback cascade that always writes to **both** `'Desk Reservations'` and `backupList_DeskReservations`; controls renamed to `btnOutlook_*` / `btnPatch_*`; legacy `btnOldSubmit` retained but disabled.
- **Canvas app `POCSUPERVISOR`** — class/scenario picker re-pointed from live `MasterScheduleList` / `'Learning Lab Sessions'` to the Hines-scoped collections `col_nationalEHRMLearningLabSessions` / `col_MasterSchedule`; Date/Time picker adds a `sessionActive_text` active-session filter; cascade `Reset()` on Role/Scenario change (Edit-form data-card churn is reordering only).
- **Canvas app `Dashboard`** — `Timer3` → `timer_loadGlobalVariables`.
- **Canvas app `App`** — `varRepoVersion` `"1.0.12" → "1.1.20"`; `Facility.Value = Text("Hines")` simplified to `= "Hines"`.
- **`src/solution.xml`** — `<Version>` `1.0.12 → 1.1.20`; description refreshed (Microsoft Teams reference removed — not functional yet).
- **`README.md`** — release badge `v1.0.12 → v1.1.20`; "Current versions" refreshed; `sessionActive_text` note.
- **`docs/PROJECT_STATUS.md`** — status summary, Canvas component version, release-history row; corrected a stale `.msapp` filename reference.
- **`src/powerApps/README.md`** — current release v1.1.20; documented the dual `.unpacked` layout (`layoutDefault/` + `layoutSourceCode/`); links to the four new docs; component version-history table.
- **`src/sharePoint/README.md`** — added a deferred-follow-up note that the v1.1.20 app references a new `MasterScheduleList.sessionActive_text` column not yet in this extraction (KI-04); schema otherwise unchanged this cycle.
- **`.github/copilot-instructions.md`** — added a "Local Python / Jupyter / Data Wrangler Setup" section (venv-on-local-disk rules, one-time setup steps, troubleshooting) for opening data files.
- **`.vscode/settings.json`** — added `python.defaultInterpreterPath` pointing to the local venv `C:\Users\…\.venvs\578-ehrm-tms`.
- **`.gitignore`** — reorganized/hardened: added Python venv & Jupyter ignores (`.venv/`, `venv/`, `.env/`, `.ipynb_checkpoints/`), `/temp/`, `/.temp/`, `/src/analytics/tms/**` (keeping `README.md` + `.url` shortcuts), and normalized local-folder / data-file ignore patterns.
- **Unpack tooling** — `pac canvas unpack` now emits a dual layout under `src/powerApps/.unpacked/` (`layoutDefault/` classic + `layoutSourceCode/` + a `*.msapr` bundle).
- **Project naming standardized** — human-facing references modernized to **578 EHRM Training App** across READMEs, `docs/`, `.github/`, `src/solution.xml` display strings, VS Code workspace/task labels, and the `v1.1.20_*` docs. Deliberately unchanged: the va.ghe.com repo name (`578-EHRM-TrainingSchedulerApp`), the local workspace folder name, the public mirror URL (`578-EHRM-TrainingBookingApp`), and the Dataverse solution identity (`EHRMTrainingBooking`, `vah_*` schema names).
- **`.github/CODEOWNERS`** — re-enabled (`* @KCoderVA` + per-path rules); previously fully commented out.
- **`src/scripts/hooks/pre-commit.ps1`, `pre-push.ps1`** — re-enabled from disabled stubs; pre-commit hard-blocks true secrets/`dist/` artifacts and warns (non-blocking) on the GUIDs/URLs/VA-emails the repo intentionally publishes; pre-push checks VERSION↔CHANGELOG↔SemVer consistency.
- **`.github/workflows/version-bump.yml`** — removed hardcoded stale component baselines (Canvas v0.0.2 / AppUserList v0.1.0) from the generated CHANGELOG/commit/release templates so automated notes are no longer wrong.
- **`.vscode/extensions.json` + workspace** — added `ms-python.python` to recommended extensions.
- **`.gitattributes`** — `*.py`/`*.sh` → `eol=lf`; `*.msapr`/`*.pdf` → `binary`; `**/.unpacked/** linguist-generated`.
- **`src/scripts/pwsh/backupProject.ps1`** — anchored the project root to `$PSScriptRoot` (was fragile `$PWD` heuristics); generalized the machine-specific path comment.
- **License headers** — standardized `Copyright 2025` → `Copyright 2025-2026` across the moved `.github` templates, `src/scripts/pwsh/powerapps-web.ps1`, and `src/solution.xml`.
- **Build-artifact naming** — the local `dist/release` Canvas package name modernized `EHRMTrainingBookingApp.msapp` → `578EHRMTrainingApp.msapp` in `tasks.json`, the workspace file, and `powerapps-web.ps1`.

### Fixed

- **Canvas app `Confirm`** — confirmation-email `Cc` variable typo `varAttendees` → `var_Attendees` (CC recipients now resolve); `Cc` expanded to include the submitter and optional attendees.
- **`src/scripts/pwsh/powerapps-web.ps1`** — `pac canvas pack`/open/status now source from `src/powerApps/.unpacked/layoutDefault` (the dual-layout unpack made the old `.unpacked` root ambiguous); corrected the help-text command path from the stale `.\docs\local\` to `.\src\scripts\pwsh\`.
- **`.vscode/tasks.json` + workspace** — corrected the `pac canvas pack` `--sources` path to `src/powerApps/.unpacked/layoutDefault` (dual-layout).
- **`.github/workflows/powerplatform-ci.yml`** — the Canvas-app validation steps now discover `CanvasManifest.json` recursively under `src/powerApps/.unpacked/` (was a fixed flat path that broke under the new `layoutDefault/` structure).
- **`.github/PULL_REQUEST_TEMPLATE.md`** — moved from `.github/ISSUE_TEMPLATE/pull_request-TEMPLATE.md` so GitHub actually applies it as the PR template.
- **`.github/commit_message-TEMPLATE.md`, `.github/release_notes-TEMPLATE.md`** — moved out of `.github/ISSUE_TEMPLATE/` (they are not issue forms and were being mis-rendered as such).
- **`.github/ISSUE_TEMPLATE/bug_report-ISSUE_TEMPLATE.md`** — fixed double `.md.md` extension.
- **`docs/CONTRIBUTORS.md`** — fixed two broken relative links (`.github/CONTRIBUTING.md` → `../.github/CONTRIBUTING.md`; `CHANGELOG.md` → `../CHANGELOG.md`).
- **`src/analytics/README.md`** — removed a documented `sql/procedures/` folder that does not exist.
- **`.editorconfig`** — added `end_of_line = lf` overrides for `*.md`, `*.json`, `*.{yaml,yml}` to match `.gitattributes` (prevents editor-vs-git line-ending churn).
- **`.github/copilot-instructions.md`** — corrected the enterprise-repo migration line to past tense (noting the GitHub mirror), the license header copyright year `2025` → `2025-2026`, and the template references to their new paths (`.github/PULL_REQUEST_TEMPLATE.md`, `.github/commit_message-TEMPLATE.md`, `.github/release_notes-TEMPLATE.md`).

### Removed

- **`docs/release-notes/v1.0.13_{commitMessage,pullRequest,releaseNotes}.md`** — the never-shipped interim v1.0.13 drafts were renamed to `v1.1.20_*` and populated.

### Notes

- Release type: **Feature / Minor** — a significant Canvas-app update (`1.0 → 1.1`); no new/removed screens.
- Canvas app component: **v1.0.12 → v1.1.20**, internally consistent (`varRepoVersion`, `AppDescription`, `.zip` all `1.1.20`).
- **Open follow-up (next patch, v1.1.21):** `CanvasManifest.BindingErrorCount` regressed `0 → 24`, all on the `Success` screen (it still references the retired flags `varMainOK` / `varBackupOK` / `varBackupSimpleOK`); to be fixed in a follow-up patch — see `src/powerApps/v1.1.20_knownIssues.md` (KI-02).
- **Packaging:** the tracked `.msapp` package was renamed to `v1.1.20_578EHRMTrainingApp.msapp` to match the release (KI-01 resolved; the `.msapp` binary content was not modified — only the filename prefix).
- **By design:** the Microsoft Teams connection is an intentional placeholder (not yet wired up; removed from `src/solution.xml`); the hard-coded PM/admin email addresses are intentional for resilience (KI-03 / KI-05 / KI-06).
- **Admin prerequisite / deferred:** the app references `MasterScheduleList.sessionActive_text` — ensure the column exists/is populated on the live site (blank = active); the SharePoint list-schema extraction under `src/sharePoint/` will be committed in a future patch (KI-04).

---

## [1.0.12] - 2026-08-25

> **First production / go-live release line.** The app went live as v1.0.0; this documents the public **v1.0.12** milestone (Canvas app v0.12.2 → v1.0.12). Project version jumps `0.12.4 → 1.0.12` (the interim 0.12.4 release-note stubs were never shipped). Full technical detail is in the per-component `v1.0.12_differenceAnalysis.md` files under [src/](src/).

### Added

- **Canvas app** — single-student **proxy registration** (a POC/supervisor can register a student on their behalf); **Learning Labs Library** class/scenario picker (new read-only SharePoint document library on `vacoehrmioeue/Sandbox`); printable **Power BI `Screen1`** (GOV-cloud embed); **series-vs-single** reservation cancellation; **bulk SuperUser autosync** in `ManageUsers`.
- **Power Automate** — new **`CreateBackups`** flow (`5bf4e999…`): Outlook-triggered on the confirmation-email subject `[REGISTERED] EHRM Learning Lab Training -`, parses the email and writes a backup reservation record.
- **Power Automate** — `SendReminders` now also posts **Microsoft Teams adaptive cards** (in addition to email).
- **SharePoint** — national EHRM **Sandbox Resource Center** reference lists added as tracked `.url` shortcuts (EHRM Roles, Scenario, Service Line, Learning Lab Sessions, Learning Lab Signups, Scenario Workflows) plus the Learning Labs Library; new `library/` and `events/` areas.
- **Analytics** — new **`SuperUserDashboard-Final`** Power BI report (WIP) and new **`tms/`** TMS-completion data-staging folder.
- **Docs** — content READMEs and verbose `v1.0.12_differenceAnalysis.md` for every component (powerApps, powerAutomate, sharePoint, analytics).

### Changed

- **`VERSION`** — `0.12.4 → 1.0.12` (first 1.x / production line).
- **Canvas app** — RBAC hardened to **default-to-`User`-first** (self-provisions an access row with a 6-month window; eliminates the new-user `AccessDenied` race); `Learning Lab Sessions` scoped to `Facility = Hines`; partial **classic → modern control** migration (host control enabled); audit trails now use `varRealEmail`.
- **`SendReminders`** — trigger polling reduced 1 min → 5 min; email send gated behind a `CreatedBy` rollout condition; actions reordered.
- **SharePoint** — `list/` reorganized into a `nationalEHRM/sandbox/` namespace; `schedule/` → `masterScheduleList/`; added `superUserList/` and `backupList_DeskReservations/`.
- **`src/solution.xml`** — version → 1.0.12; description refreshed; `SendReminders` + `CreateBackups` added to root components (regenerate on next `pac solution export`).
- Component READMEs (powerApps, powerAutomate, sharePoint, analytics, powerBI) rewritten/updated for the import audience.

### Removed

- **Canvas app** — deleted two dead Microsoft-template screens (`CreateMeeting`, `Screen3`); screen count 21 → 20.
- **Security** — removed the hard-coded developer **impersonation backdoor** in `App.OnStart` (it previously spoofed one developer's identity to another user).

### Fixed

- **Canvas app** — binding errors driven **120 → 0**: pervasive `IsBlankOrError()` guards; `Tabs`/`Tabs_3` empty-menu `TemplateSize` guard; `Tabs_3` width `&` → `*` bug; `Calendar` invalid hex `#0707077` → `#070707`.

### Notes

- Public release is **v1.0.12**; the `.msapp` and flow `.zip` artifacts are named `v1.0.12_*` to match. *(The `.msapp` binary's internal build number aligns fully on the next export from the editor at version 1.0.12.)*
- A ~6.6 GB `OneDrive_1_8-21-2026.zip` sits in `src/sharePoint/library/.../learningLabLibrary/local/` (git-ignored; intentionally retained as developer-only content).
- `src/sharePoint/searchConfig/SearchConfiguration.xml` restored (valid baseline search-schema export).
- Assets: no tracked/public changes this cycle.

---

## [0.12.3] - 2026-08-20

> **Power Automate release:** introduces the new `SendReminders` ("Send Email Reminder") flow and refreshes the `AppUserList` flow export. No Canvas app changes — the Canvas app component remains **v0.12.2**.

### Added

- **New Power Automate flow `SendReminders` ("Send Email Reminder")** in `src/powerAutomate/SendReminders/`:
  - Unpacked source under `.unpacked/Microsoft.Flow/flows/ecd1d899-5df4-4795-a98b-f1a1b55ee837/`.
  - Adaptive-card email design at `adaptiveCards/v0.12.4_flowSendReminders_adaptiveCard.json` — sends a "You are scheduled for EHRM Learning Lab training!" confirmation/reminder pulling name, email, role, scheduled-by, and access window from `DeskAccessControl`.
  - Packed export `.zip/v0.12.2_578EHRMTrainingApp_SendEmailReminder_20260812115737.zip` (local-only; `.zip` is git-ignored).
  - Directly addresses the previously-tracked roadmap item to build the reminder flow.
- **`assets/images/screenshots/2026.08.12_confirmationEmailChangeRequest.png`** — screenshot of the `AppUserList` access-change confirmation email.

### Changed

- **`VERSION`** — `0.12.2 -> 0.12.3`.
- **`src/powerAutomate/AppUserList/`** — flow re-exported (connection/API/manifest map refresh); export `.json` renamed with the `v0.12.2_` project-version prefix (`578EHRMTrainingApp_AppUserList.json -> v0.12.2_578EHRMTrainingApp_AppUserList.json`).
- **`src/powerAutomate/README.md`** — documented the new `SendReminders` flow and the `AppUserList` re-export; added a component-version table.
- **`README.md`** — project badge and current-version references updated to v0.12.3; Power Automate component list now includes `SendReminders`.
- **`docs/PROJECT_STATUS.md`** — status summary, component versions, release history, and roadmap updated for the new reminder flow.

### Notes

- Canvas app component unchanged (remains **v0.12.2**); this is a Power Automate-only patch.
- These `src/powerAutomate/**` changes were intentionally excluded from the v0.12.2 release and are landed here.
- The superseded older adaptive-card design `v0.12.2_flowSendReminders_adaptiveCard.json` was moved to local-only `archive/` (git-ignored).

---

## [0.12.2] - 2026-08-12

> **Go-live readiness release:** this version advances the project-wide release line to `0.12.2` and aligns the Canvas app, solution manifest, and release artifacts around a single semantic baseline for imminent production deployment.

### Added

- **Canvas analysis documentation (new v0.12.2 set) in `src/powerApps/`:**
  - `v0.12.2_diffAnalysis.md`
  - `v0.12.2_changeSummary.md`
  - `v0.12.2_knownIssues.md`
  - `v0.12.2_recommendations.md`
- **Release-note artifacts for v0.12.2 in `docs/release-notes/`:**
  - `v0.12.2_commitMessage.md`
  - `v0.12.2_pullRequest.md`
  - `v0.12.2_releaseNotes.md`

### Changed

- **`VERSION`** — `0.9.27 -> 0.12.2`.
- **`src/solution.xml`** — solution `<Version>` updated `0.9.26 -> 0.12.2`; description refreshed to v0.12.2 go-live context.
- **`README.md`** — project badge and current-version references updated to v0.12.2.
- **`docs/PROJECT_STATUS.md`** — release history, component baseline, status summary, connector/data-source references, and roadmap text updated for v0.12.2.
- **`src/powerApps/README.md`** — current section switched to v0.12.2, version-history table extended, and current data-source/screen inventory updated.
- **`docs/release-notes/v0.9.27_commitMessage.md`**, **`docs/release-notes/v0.9.27_pullRequest.md`**, **`docs/release-notes/v0.9.27_releaseNotes.md`** — template placeholders replaced with populated v0.12.2-ready content for continuity with existing naming cycle.

### Fixed

- **Version identity drift corrected** — app/package/manifest/repo release baselines now align at `0.12.2`.
- **Canvas metadata quality improved** — `BindingErrorCount` reduced from `329` to `120` (remaining issues are tracked as follow-up work).

### Removed

- **Legacy screen set removed from active app topology:** `alt_ManageDesks`, `Screen1`, `Screen2`.

### Notes

- **Screen topology update:** Added `ManageUsers` and `CreateMeeting`; current net screen count is 21.
- **Data-source expansion:** Current bindings now include `MasterScheduleList`, `SuperUserList`, `backupList_DeskReservations`, and `Learning Lab Sessions`.
- **Deferred integration fields remain intentional:** `OutlookEventID`, `OutlookSeriesID`, and `ParentReservationID` are still app-layer deferred and require companion flow completion.
- **Known follow-up:** complete App Checker cleanup for remaining binding warnings before final production hardening sign-off.

---

## [0.9.26] - 2026-08-04

> **Version realignment:** the project-wide version jumps `0.8.16` → `0.9.26` to re-align the repository release line with the Canvas app's independently-advancing version (now **v0.9.26**), continuing the alignment strategy begun at `0.8.16`. This **supersedes the never-completed `0.8.17`** cycle — its blank `docs/release-notes/v0.8.17_*` stubs were renamed and filled in as `v0.9.26_*`, and no `[0.8.17]` release was ever published.
>
> **This release DOES change the SharePoint schema** (contrast with `[0.8.16]`, which had none): the `Desk Reservations` list gained ~40 columns and the `Desks` list was normalized. See below and `src/powerApps/v0.9.26_recentChangesSummary.md` §7.

### Added

- **Canvas app v0.9.26 unpacked source** — the updated Canvas app was exported and unpacked into `src/powerApps/.unpacked/` (package `src/powerApps/.msapp/v0.9.26_578EHRMTrainingApp.msapp`, tracked via `.gitignore` `!*.msapp`, replacing the prior v0.8.14 package). Where v0.8.14 was about *access*, v0.9.26 is about *data* — every booking is now a complete, persisted training record:
  - **`Desk Reservations` SharePoint list schema expanded by ~40 columns**, grouped into **submitter** (who created the request), **student/attendee** (who the training is for, incl. manager email), **reservation** (scenario / role / session start-end / decomposed location), **narrative bodies** (agreement / description / comments / invite body), **trainer approval** (received → approved → recorded-in-Excel lifecycle), and **automated-reminder** tracking (1 week / 72 h / 1 h pre-class + 24 h post-create, for student and trainer). This is the backbone of the release.
  - **Class/Session Picker is now persisted** — the **Confirm** SUBMIT `Patch` writes the full scenario/role/session/location plus separate submitter and student identities into the new columns (previously displayed but never saved).
  - **Booking on behalf of others** — POCSUPERVISOR gained an attendee people-picker (`var_Attendees`); the app records the **submitter** (real signed-in user) and the **student** (chosen attendee) as distinct fields, and generates a structured `Title` (`<attendee> – <category> - <scenario> (<role>)`).
  - **POCSUPERVISOR reworked (`+63 KB`)** — semantic picker control names (`dropdown_ScenarioPicker`/`RolePicker`/`DateTimePicker`/`LocationPicker`), a live HTML selection summary, a scenario-materials deep-link, and an admin `RESET` button.
  - **Reservation Details enriched** — surfaces scenario/role/session/submitter and a *"Contact the EHRM Trainers about this item (#ID)"* action.
  - **Two modern control templates** (`modernText`, `modernTextInput`) registered and used in the reworked forms.
  - Full file-by-file structural/behavioral diff with per-change rationale: **`src/powerApps/v0.9.26_recentChangesSummary.md`** (renamed from `v0.8.14_recentChangesSummary.md`).
- **`docs/release-notes/v0.9.26_commitMessage.md`**, **`v0.9.26_pullRequest.md`**, **`v0.9.26_releaseNotes.md`** — authored release artifacts for this release (renamed from the blank `v0.8.17_*` stubs).

### Changed

- **`VERSION`** — 0.8.17 → 0.9.26 (see version-realignment note above).
- **`README.md`** — release badge v0.8.16 → v0.9.26; Canvas app component version v0.8.14 → v0.9.26 with a training-record description.
- **`src/powerApps/README.md`** — updated header to v0.9.26, added a "What changed in v0.9.26 (current)" narrative, demoted the v0.8.14 section to "previous", added a v0.9.26 component version-history row, and refreshed the data-sources / screenshots notes.
- **`docs/PROJECT_STATUS.md`** — status summary, component versions, release history table, data model, and roadmap updated for v0.9.26 / Canvas app v0.9.26.
- **`src/solution.xml`** — Power Platform solution `Version` 0.3.4 → 0.9.26; description refreshed to current v0.9.26 features.
- **`src/sharePoint/README.md`** — documented the `Desk Reservations` schema expansion and the `Desks` normalization.
- **`assets/images/` reorganized** — loose image files consolidated into categorized subfolders (`graphics/`, `icons/`, `logos/`, `objects/`, `screenshots/`); the in-app screenshots moved from `assets/screenshots/` → `assets/images/screenshots/appGuide/` (the `src/powerApps/README.md` screenshot links were repointed accordingly).
- **`Desks` SharePoint list normalized** — legacy untyped/duplicate columns removed in favor of typed `*_choice` / `*_text` / `*_boolean` columns; `DeskSelect` / `ManageDesks` / `NewDesk` re-bound to the cleaned schema.
- **`App.OnStart`** — `varRepoVersion` corrected `0.8.12` → `0.9.26`; `varIsImpersonating` detection logic corrected (was inverted).

### Removed

- **3 legacy `Desk Reservations` columns** — `DeskFloor`, `Floor`, `Reason for desk reservation` (superseded by the new decomposed-location and narrative-body columns).
- **Prior Canvas artifacts superseded** — the v0.8.14 `.msapp` package and `src/powerApps/v0.8.14_recentChangesSummary.md` were replaced (the v0.8.14 change summary was retained locally under `archive/`).
- **Abandoned `v0.8.17_*` release-note stubs** — renamed/refilled as `v0.9.26_*`.
- **6 unused desk-specific sample images** — the `mapBldg110` / `mapFloor6` / `mapDesk3` / `RoomGA141` maps and the `Desk3` / `RoomGA141` photos (no references remain outside the app's own internal asset copies).
- **`docs/release-notes/v0.8.16_*`** — prior release notes rotated out of `docs/release-notes/` (retained under `archive/`).

### Fixed

- **Class/Session Picker persistence gap** — the `varPopUp_ClassPicker_*` / `var_reservation*` values are now written to SharePoint in the Confirm SUBMIT `Patch` (was follow-up §9 item 1 of the v0.8.14 summary).
- **In-app version stamp** — `App.OnStart` `varRepoVersion` now reads `0.9.26`, so the Dashboard version badge is accurate.
- **Impersonation detection** — `varIsImpersonating` now evaluates `varRealEmail <> varTargetEmail` (the v0.8.14 expression was inverted).

### Notes

- **Known follow-ups (see `src/powerApps/v0.9.26_recentChangesSummary.md` §9):**
  - `BindingErrorCount` rose **49 → 329** — validate in the Power Apps App Checker before production deployment (likely references to the removed columns plus the modern Text/TextInput control migration).
  - The **trainer** and **reminder** columns are inserted **blank** by the app — they are the schema contract for companion **Power Automate** approval/reminder flows that still need to be built/deployed (`src/powerAutomate/`). `OutlookEventID`/`OutlookSeriesID` are likewise deferred to a flow.
  - Residual version drift: the manifest `AppDescription` reads `v0.9.17` while the `.msapp`/`varRepoVersion` read `0.9.26`.
- **Open security gap (carried forward):** new/unknown users are still auto-granted the `User` access level rather than `AccessDenied`. Populating `DeskAccessControl.AccessLevel_Text` for all intended users, and deciding the unknown-user default, remains a required admin action.

---

## [0.8.16] - 2026-07-28

> **Version alignment:** With this release the project-wide version jumps from `0.3.8` to `0.8.16` to bring the repository release line onto the Canvas app's independently-advancing `0.8.x` version series. The Canvas app component advances **v0.3.4 → v0.8.14** (the app-internal version strings still show minor drift — `App.OnStart` sets `varRepoVersion "0.8.12"` and the Dashboard timer shows the prior stamp — tracked as a follow-up). This supersedes the note in the `[0.3.8]` entry below, which stated the Canvas app "remains v0.3.4" and that the v0.8.14 app had "not yet been exported/unpacked."

### Added

- **Canvas app v0.8.14 unpacked source** — the substantially updated Canvas app was exported and unpacked into `src/powerApps/.unpacked/` (package `src/powerApps/.msapp/v0.8.14_578EHRMTrainingApp.msapp`, tracked via `.gitignore` `!*.msapp`, replacing the prior v0.3.4 package). This is the largest functional advance since the baseline:
  - **App-wide role-based access control (RBAC) engine** — `App.OnStart` grew from a 1-line version stub into a full RBAC + auto-provisioning + impersonation engine. Eight access tiers (`AccessDenied` → `View-only` → `User` → `SuperUser` → `Manager` → `ServiceChief` → `ProjectLeader` → `AppAdmin`) are read live per-user from `DeskAccessControl` and wired into the navigation menu (`colMenu`, moved out of `Dashboard.OnVisible`), Dashboard messaging, calendar `DisplayMode`/`Items` filters, and admin-only controls.
  - **Impersonation ("act as another user")** — admins get a hidden Dashboard combobox that re-renders the entire app as any selected user (support/troubleshooting and booking on behalf of others); the real signed-in identity is captured separately and auto-provisioning never writes while impersonating.
  - **Zero-touch user onboarding** — first-launch users with no `DeskAccessControl` row are auto-provisioned at the default `"User"` level (Entra ID, timestamps, manager email via `Office365Users.Manager`).
  - **Training Class/Session Picker** — new `ctn_PopUp_ClassPicker` popup on `POCSUPERVISOR` (Scenario → Role → Date/Time session → Location), with a deep-link into the SharePoint Learning Lab Workbook library and selections echoed on the Confirm screen.
  - **New `alt_ManageDesks` screen** — modern responsive CRUD console for the `Desks` list, staged alongside legacy `ManageDesks` ahead of a planned cutover (22 screens total).
  - **Dashboard redesign** — dark-navy theme, mascot banner, role-aware welcome / "ACCESS DENIED" / "VIEW ONLY" messaging, author/version timer.
  - **Assets & components** — image assets grew from 6 → 38; new `Tabs_altColor` component.
  - Full file-by-file structural/behavioral diff with per-screen rationale: **`src/powerApps/v0.8.14_recentChangesSummary.md`** (new).
- **`docs/release-notes/v0.8.16_commitMessage.md`**, **`v0.8.16_pullRequest.md`**, **`v0.8.16_releaseNotes.md`** — populated release artifacts for this release.

### Changed

- **`VERSION`** — 0.3.8 → 0.8.16.
- **`README.md`** — release badge v0.3.8 → v0.8.16; Canvas app component version v0.3.4 → v0.8.14.
- **`src/powerApps/README.md`** — updated header to v0.8.14, added a "What changed in v0.8.14 (current)" narrative, demoted the v0.3.4 section to "previous", added a v0.8.14 component version-history row, and updated the screen inventory (21 → 22 screens; added `alt_ManageDesks`).
- **`docs/PROJECT_STATUS.md`** — status summary, component versions, release history table, data model, and RBAC section updated for v0.8.16 / Canvas app v0.8.14.

### Notes

- **Data sources and connections are unchanged** — no SharePoint schema or connector changes at the app-manifest level.
- **Open security gap (carried forward from `[0.3.8]`):** new/unknown users are still auto-granted the `User` access level rather than `AccessDenied`. Populating `DeskAccessControl.AccessLevel_Text` for all intended users, and deciding the unknown-user default, remains a required admin action.
- **Known follow-ups:** the Class/Session Picker values are displayed on Confirm but not yet persisted in the SUBMIT `Patch`; app-internal version strings show minor drift (msapp `v0.8.14`, `varRepoVersion "0.8.12"`, hardcoded Dashboard stamp, `VERSION` `0.8.16`) to be reconciled. See `src/powerApps/v0.8.14_recentChangesSummary.md` §9.

---

## [0.3.8] - 2026-07-28

### Added

- **`src/analytics/`** — New repository component for reporting/data-analysis, replacing the previously-aspirational (never populated) flat `src/powerBI/` and `src/sql/` placeholders described in `copilot-instructions.md`:
  - **`src/analytics/powerBI/.pbit/Signup Tool.pbit`** — First tracked Power BI report template (sign-up/attendance analytics).
  - **`src/analytics/powerBI/.pbix/`**, **`src/analytics/powerBI/local/`**, **`src/analytics/sql/procedures/`**, **`src/analytics/sql/queries/`**, **`src/analytics/sql/local/`** — Scaffolded subfolders (currently empty; local-only where applicable).
  - **`src/analytics/README.md`** — New component README documenting the Power BI / SQL structure and current (early-stage) status.
- **`src/sharePoint/`** — Restructured SharePoint component (see "Changed" below for what it replaces):
  - **`src/sharePoint/list/{deskAccessControl,deskReservations,desks}/local/`** — Raw list export data (CSV/XLSX), local-only/git-ignored.
  - **`src/sharePoint/list/schedule/`** — New 4th list scaffold (no schema exported yet; staged from `SULL_Jesse_Brown_Schedule_7.10.26 - Integrated.xlsx`) in support of the ongoing "desk reservation" → "training booking" terminology migration.
  - **`src/sharePoint/searchConfig/SearchConfiguration.xml`** — New tracked SharePoint search configuration export.
  - **`src/sharePoint/README.md`** — New component README documenting the `list/<listName>/local/` structure, list status table, and provenance of the prior flat layout.
- **`assets/images/Spinner.gif`** — New loading-spinner UI asset.
- **`assets/images/mascot_banner_croppedHighRes.png`** — Higher-resolution variant of the existing cropped mascot banner (`mascot_banner_cropped.png`).
- **`assets/local/`** — New local-only staging area (git-ignored) for raw screen recordings, e.g. a ~106 MB app walkthrough video (`video/SU LL Sign up APP EHRMIO.webm`).
- **`docs/release-notes/v0.3.8_commitMessage.md`**, **`v0.3.8_pullRequest.md`**, **`v0.3.8_releaseNotes.md`** — Fresh v0.3.8 release artifact stubs (populated for this release).

### Changed

- **`VERSION`** — 0.3.7 → 0.3.8
- **`README.md`** — Release badge updated v0.3.7 → v0.3.8; release date updated to 2026-07-28; "Repository layout" section updated to reference `src/analytics/` and clarify `src/sharePoint/` now covers lists + search config.
- **`.gitignore`** — Repository hygiene follow-up:
  - Added **§11 `**/local/`** — a generic rule ignoring any folder literally named `local` anywhere in the repo (covers `assets/local/`, `src/analytics/{powerBI,sql}/local/`, `src/sharePoint/list/*/local/`, and any future local-only folder), closing the gap that previously left files like the `.webm` recording above completely untracked by any rule.
  - Updated the stale §3 (`config/`) and §10 (data files) comments — both previously noted "N files remain tracked pending `git rm --cached`"; confirmed via `git ls-files` that this cleanup was already completed (0 tracked files under `config/` or `src/sharePoint/` at HEAD), so the notes now describe the resolved state instead of a pending action.
  - Updated the §10 negation example path from the old flat `src/sharePoint/Desks/Desks.csv` to the new `src/sharePoint/list/desks/local/Desks.csv`.
  - `Last updated` bumped to 2026-07-28.
- **`src/sharePoint/`** — Superseded the flat per-list sample layout (`Desk Reservations/`, `DeskAccessControl/`, `Desks/`) with the `list/<listName>/local/` + `searchConfig/` structure described above. The prior layout was already archived locally to `archive/src/sharePoint/` and was never tracked in git under its new paths (the previously-tracked sanitized CSVs at the old paths had already been untracked in a prior cleanup pass).
- **`src/powerAutomate/AppUserList/README.md`** — Updated the `DeskAccessControl.csv` sample path reference from the old `src/sharePoint/DeskAccessControl/DeskAccessControl.csv` to the new `src/sharePoint/list/deskAccessControl/local/DeskAccessControl.csv`.
- **`src/powerApps/README.md`** — Markdown table formatting normalized (column widths/spacing only; no content change).
- **`docs/PROJECT_STATUS.md`** — Comprehensive refresh (had not been updated since v0.3.6, despite two intervening releases): status summary and release history table brought current through v0.3.8; repository contents/exclusions sections corrected to match the resolved `.gitignore` tracking state and new `src/analytics/` + `src/sharePoint/` structure; data model section updated to mention the new `Schedule` list scaffold.
- **`.github/copilot-instructions.md`** — "Core Project/Workspace Components" list updated: the separate aspirational `Power BI (src\powerBI\)` and `SQL (src\sql\)` bullets are consolidated into a single `Analytics (src\analytics\powerBI\, src\analytics\sql\)` line reflecting the structure actually adopted.
- **`config/`** — Local-only architecture/runbook/tooling folder relocated to `archive/src/config/` per the project's archive conventions (folder is fully git-ignored; this is a local filesystem change only, not a tracked-content change).

### Removed

- **`docs/release-notes/v0.3.7_commitMessage.md`** — Rotated out of the live `docs/release-notes/` folder as part of the v0.3.7 → v0.3.8 artifact cycle.
- **`docs/release-notes/v0.3.7_pullRequest.md`** — Rotated out (same cycle).
- **`docs/release-notes/v0.3.7_releaseNotes.md`** — Rotated out (same cycle).

### Notes

- Release type: **Maintenance/Patch** — repository restructuring (SharePoint + new Analytics component), asset additions, and documentation catch-up; no functional changes to Canvas app or Power Automate.
- Canvas app baseline remains v0.3.4 (unchanged). A substantially updated Canvas app (targeted v0.8.14 in the Power Apps web editor) is in progress but has not yet been exported/unpacked into `src/powerApps/`; it will be evaluated and documented in a future release once available.
- `AppUserList` flow baseline remains v0.1.0 (unchanged).
- Resolves the "pending tracking cleanup" item first raised in the v0.3.6 entry and tracked in `docs/release-notes/v0.3.7_priorityWorklist.md` §5.1: `config/` and `src/sharePoint/*.csv` are now confirmed fully untracked from git (no `git rm --cached` action remains outstanding).
- Addresses `v0.3.7_priorityWorklist.md` §5.2 ("Core Components" claim reconciliation) via Path A (making Power BI/SQL real, under a consolidated `src/analytics/` grouping) rather than the alternative of demoting them to a "planned" list.
- **Security gap still open** (carried forward from v0.3.7, tracked in `v0.3.7_priorityWorklist.md` §1.1): New unknown users are still auto-granted `User` access instead of `AccessDenied` in the Canvas app RBAC default. No Canvas app changes are included in v0.3.8; this remains targeted for the next Canvas app update.

---

## [0.3.7] - 2026-07-17

### Added

- **`assets/images/`** — 21 new app branding and UI image files committed to version control for the first time, covering the full visual asset library:
  - Site theme / header: `23715-Hines-Site-Theme-DASH-cheetah_14x9-SCREEN.png`
  - People/staff banner: `banner_genericPeople.png`
  - UI button graphics: `button_getSupport.png`, `button_upcoming60Days.png`, `button_upcoming90Days.png`
  - Feature/role icons: `icon_bullhorn.png`, `icon_computerReports.png`, `icon_heartHands.jpg`, `icon_silhouetteAlert.png`, `icon_silhouetteChecklist.png`, `icon_silhouetteCrowd.png`, `icon_silhouetteExecutives.png`, `icon_silhouetteExecutivesCheckmark.png`, `icon_silhouetteReports.png`
  - Super-user role image: `image_genericSuperUser.png`
  - Mascot variants: `mascot_banner_cropped.png`, `mascot_banner_highRes.png`, `mascot_iconHorizontal_peachBackground.png`, `mascot_iconRound_transparent.png`, `mascot_iconVertical_whiteBackground.png`, `mascot_icon_lowRes.png`
- **`src/scripts/pwsh/backupProject.ps1`** — New PowerShell 7 script that creates a timestamped `.zip` archive of the entire workspace to `archive/backup/` (git-ignored). Compresses to `$env:TEMP` first, runs 7-Zip integrity validation (`7z t`), then moves to the permanent location and re-validates. Auto-detects the project root whether invoked from `src/scripts/pwsh/` or the workspace root.
- **`docs/release-notes/v0.3.7_commitMessage.md`** — Fresh v0.3.7 commit message artifact (populated for this release).
- **`docs/release-notes/v0.3.7_pullRequest.md`** — Fresh v0.3.7 PR description artifact (populated for this release).
- **`docs/release-notes/v0.3.7_releaseNotes.md`** — Fresh v0.3.7 release notes artifact (populated for this release).
- **`docs/release-notes/v0.3.7_priorityWorklist.md`** — Comprehensive developer planning document listing all Canvas app security fixes, feature improvements, and repository health items planned for v0.3.7 and near-term. Generated during the 2026-07-14 project deep-dive (Sections 1–6: RBAC security, UX, training schedule, admin features, repo health, and deferred v0.4.x backlog).

### Changed

- **`VERSION`** — 0.3.6 → 0.3.7
- **`README.md`** — Release badge updated v0.3.6 → v0.3.7; release date updated to 2026-07-17.
- **`CHANGELOG.md`** — [0.3.7] entry added (this entry).

### Removed

- **`src/scripts/pwsh/enterpriseCommitGuide.ps1`** — Removed from tracked source and relocated locally to `docs/release-notes/releaseTemplates/` (git-ignored). These release-cycle orchestration scripts are better co-located with the release artifact templates they operate on; they were incorrectly placed in `src/scripts/pwsh/` when first added in v0.3.5.
- **`src/scripts/pwsh/postEnterpriseCommitArchival.ps1`** — Same rationale and relocation as `enterpriseCommitGuide.ps1` above.
- **`docs/release-notes/v0.3.6_commitMessage.md`** — Rotated out of the live `docs/release-notes/` folder as part of the v0.3.6 → v0.3.7 artifact cycle.
- **`docs/release-notes/v0.3.6_pullRequest.md`** — Rotated out (same cycle).
- **`docs/release-notes/v0.3.6_releaseNotes.md`** — Rotated out (same cycle).

### Notes

- Release type: Maintenance/Patch — repository asset additions, developer tooling, and ALM housekeeping; no functional changes to Canvas app, Power Automate, or SharePoint.
- Canvas app baseline remains v0.3.4 (unchanged).
- `AppUserList` flow baseline remains v0.1.0 (unchanged).
- **Security gap still open** (tracked in `v0.3.7_priorityWorklist.md` §1.1): New unknown users are auto-granted `User` access instead of `AccessDenied` in the Canvas app RBAC default. Fix requires a Canvas app editor change, re-export, and unpack — targeted for the next Canvas app update.
- **Pending tracking cleanup** (carried forward from v0.3.6): 3 `config/` files and 10 `src/sharePoint/*.csv` files remain in the git index until `git rm --cached` is explicitly run. See worklist item 5.1 in `v0.3.7_priorityWorklist.md`.

---

### Added

- **`docs/release-notes/v0.3.6_commitMessage.md`** — Fresh template stub created by the post-v0.3.5 artifact rotation (`postEnterpriseCommitArchival.ps1`); ready for population before the release commit.
- **`docs/release-notes/v0.3.6_pullRequest.md`** — Fresh template stub (same post-v0.3.5 rotation).
- **`docs/release-notes/v0.3.6_releaseNotes.md`** — Fresh template stub (same post-v0.3.5 rotation).

### Changed

- **`.gitignore`** — Comprehensive overhaul for security hardening and repo hygiene (2026-07-14):
  - Added `/config/` — now fully ignores the entire root-level `config/` directory; previously only `config/local/` and `config/logs/` were excluded. The 3 files currently tracked under `config/` (`ARCHITECTURE.md`, `ALM-RUNBOOK.md`, `alm.ps1`) remain in the git index until explicitly untracked with `git rm --cached -r config/`.
  - Added `/.git/` — explicit entry for documentation clarity (Git always protects this directory internally; entry is redundant but intentional).
  - Added full suite of compressed archive format rules: `**/*.7z`, `**/*.gz`, `**/*.bz2`, `**/*.tar`, `**/*.tgz`, `**/*.tar.gz`, `**/*.tar.bz2`, `**/*.rar` (previously only `*.zip` was covered).
  - Added spreadsheet and data list file type rules: `**/*.csv`, `**/*.tsv`, `**/*.xlsx`, `**/*.xls`, `**/*.xlsm`, `**/*.xlsb`, `**/*.ods` — prevents PII or sensitive VA data files from being committed accidentally. The 10 sanitized CSVs currently tracked under `src/sharePoint/` remain in the git index until explicitly untracked.
  - Fixed `/docs/release-notes/releaseTemplates/` — added root-anchoring `/` prefix for consistency with all other directory rules (rule was already working but was not root-anchored).
  - Removed redundant `config/local/` and `config/logs/` entries — now superseded by the broader `/config/` rule.
  - Updated `Last updated` date to 2026-07-14; refreshed section numbering (now §1–§10) and added instructional inline comments to §9 and §10 guiding use of `!` negation for per-file exceptions.
- **`VERSION`** — 0.3.5 → 0.3.6 (automated by `postEnterpriseCommitArchival.ps1` post-v0.3.5 release rotation).

### Removed

- **`docs/release-notes/v0.3.5_commitMessage.md`** — Rotated out of the live `docs/release-notes/` folder by `postEnterpriseCommitArchival.ps1` as part of the v0.3.5 → v0.3.6 artifact cycle.
- **`docs/release-notes/v0.3.5_pullRequest.md`** — Rotated out of the live `docs/release-notes/` folder (same post-release rotation).
- **`docs/release-notes/v0.3.5_releaseNotes.md`** — Rotated out of the live `docs/release-notes/` folder (same post-release rotation).

### Notes

- Release type: Patch — repository hygiene and `.gitignore` security hardening; no functional changes to Canvas app, Power Automate, or SharePoint.
- Canvas app baseline remains v0.3.4 (unchanged).
- `AppUserList` flow baseline remains v0.1.0 (unchanged).
- **Pending tracking cleanup** (requires explicit `git rm --cached` before or alongside this release commit):
  - `config/` — 3 files currently tracked (`config/architecture/ARCHITECTURE.md`, `config/runbooks/ALM-RUNBOOK.md`, `config/tools/pac/alm.ps1`) will remain in the remote repo until `git rm --cached -r config/` is run.
  - `src/sharePoint/` — 10 sanitized CSV files currently tracked will remain in the remote repo until individually removed or until a decision is made on which (if any) to retain as public-facing samples. Use `git rm --cached -r src/sharePoint/` or `!path/to/file.csv` negation entries for retained files.

---

## [0.3.5] - 2026-07-10

### Added

- **`src/scripts/pwsh/enterpriseCommitGuide.ps1`** — New enterprise-grade PowerShell 7 script that fully automates the release branch/commit/push/PR/checks/merge/sync cycle for VA GHES environments. Validates prerequisites (VERSION + all three release artifact `.md` files), creates a `pr/release-vX.Y.Z` branch, commits all staged changes using the first line of `_commitMessage.md` as the title, opens a draft PR with `gh pr create --body-file`, watches CI checks with `gh pr checks --watch`, marks ready, merges, and re-syncs the local `main` branch. Supersedes the manual `docs/local/v6_manualRepoManagement.md` workflow guide.
- **`src/scripts/pwsh/postEnterpriseCommitArchival.ps1`** — New PowerShell 7 script that performs the three-step post-release artifact rotation: (1) archives current live `docs/release-notes/v*_commitMessage.md`, `v*_pullRequest.md`, and `v*_releaseNotes.md` files to `.\archive\docs\release-notes\` (with timestamp suffix on name collision); (2) renames the live files by swapping the old version prefix with the next version from `.\VERSION`; (3) overwrites renamed files with fresh template content from `.\docs\release-notes\releaseTemplates\`, leaving them ready for the next release cycle.
- **`.github/prompts/`** — Four new Copilot Chat prompt files (`.prompt.md` format) that act as AI-driven release documentation agents. Each reads the current `VERSION`, runs `git status/diff/log` commands, analyzes all pending workspace changes, and populates `{{PLACEHOLDER}}` fields in the targeted release artifact documents. Scopes:
  - `enterprisePrepareAll.prompt.md` — all three release artifacts (`_commitMessage.md`, `_pullRequest.md`, `_releaseNotes.md`) plus a `CHANGELOG.md` entry in a single pass
  - `enterprisePrepareCommit.prompt.md` — commit message artifact + CHANGELOG entry
  - `enterprisePreparePR.prompt.md` — pull request artifact only
  - `enterprisePrepareRelease.prompt.md` — release notes artifact only

### Changed

- **`VERSION`** — 0.3.4 → 0.3.5
- **`CHANGELOG.md`** — [0.3.5] entry added (this file)

### Removed

- **`docs/release-notes/v0.3.4_commitMessage.md`** — removed from live folder as part of v0.3.4→v0.3.5 artifact rotation; previously committed with the v0.3.4 release
- **`docs/release-notes/v0.3.4_pullRequest.md`** — removed from live folder (same rotation)
- **`docs/release-notes/v0.3.4_releaseNotes.md`** — removed from live folder (same rotation)

### Notes

- Release type: Patch — developer tooling and ALM infrastructure only; no functional Canvas app, Power Automate, or SharePoint changes
- Canvas app baseline remains v0.3.4 (unchanged)
- `AppUserList` flow baseline remains v0.1.0 (unchanged)

---

## [0.3.4] - 2026-07-09

### Added

- **Canvas app `scrn_DailyCal` screen** — New "Daily Calendar List" screen replacing the deprecated `scrn_WeeklyCal_1`. Displays a filterable daily training room reservation list ("Daily Training Room List") with ID#, Desk Reservation Info, and POC Comments columns. Built on the modern Power Apps container grid layout (6 col × 6 row).
- **Canvas app role-based access control (RBAC)** — `Dashboard.OnVisible` now resolves the current user's `AccessLevel_Text` from the `DeskAccessControl` SharePoint list and builds `colMenu` conditionally across 8 access tiers: `SuperUser`, `AppAdmin`, `Manager`, `ServiceChief`, `ProjectLeader`, `User`, `View-only`, `AccessDenied`. Users with `AccessDenied` receive an empty menu.
- **Canvas app `userAccessDemographics` collection** — Populated on Dashboard load with the current user's full access control record for downstream use.
- **Canvas app `App.OnStart` version variable** — `Set(varGetRepo_ProjectVersion, "0.3.4")` added to `App.OnStart` (previously empty), initializing a global version string displayed in the Dashboard top-left corner.
- **Canvas app smart scheduling default time** — `chkWeekDays.OnVisible` now calculates and injects a default start time rounded up to the nearest 15-minute boundary from current clock time.
- **Canvas app booking conflict detector** — `chkWeekDays` surfaces all existing reservations on the selected date in a live "Existing reservations already booked" gallery, visible before the user continues.
- **Canvas app `MyAppts` — explicit action buttons** — Added "View This" (green) and "Cancel This" (red) buttons inside the `gallUpcoming` gallery template, replacing icon-only navigation.
- **Canvas app cancellation confirmation dialog** — `MyAppts` shows a modal "Confirm Cancellation?" overlay (NEVERMIND / CONFIRM) before any reservation cancellation executes.
- **Canvas app scheduling dropdowns** — New `ddImportance` (Normal/High/Low), `ddReminder` (minute intervals), and `ddRecurrenceFrequency` (None/Daily/Weekly) controls on `chkWeekDays` for richer booking options.
- **Canvas app O365 Users connector actions** — Added `MyProfileV2`, `ManagerV2`, `UserProfileV2` to the connector manifest.
- **Screenshots (v0.3.4)** — 19 app screenshots captured 2026-07-09 and stored under `assets/screenshots/` (renamed from `v0.2.7_*` to `v0.3.4_*`; `scrn_WeeklyCal1` renamed to `scrn_DailyCal`).
- **`.github/ISSUE_TEMPLATE/commit_message-TEMPLATE.md`** — New commit message template modeled on the v0.3.4 commit style; Conventional Commits format with type/scope/version title line, Context section, per-file-area change bullets, documentation sub-sections for updated/new/renamed files, and an inline type and scope reference guide.

### Changed

- **Canvas app `Dashboard` — gallery filter** — `gallMyReservationsPreview` filter simplified to `'Reserved By'.Email` only (removed the OR `'Created By'.Email` condition).
- **Canvas app `Dashboard` — calendar button** — `Button5` text "Click to see calendar" → "View calendars!"; height 94→37, width 240→333.
- **Canvas app `Dashboard` — reason label** — `Label6` height 26→94px, `Overflow = Scroll`, `VerticalAlign = Top` to support multi-line text.
- **Canvas app `chkWeekDays` — advance booking window** — `DaysAheadRestriction` 180 → **230 days**.
- **Canvas app `chkWeekDays` — auto 1-hour duration** — `ContinueDatebtn.OnSelect` pre-calculates `varEventEndTime = varEventStartTime + 60 minutes`.
- **Canvas app `MyAppts` — past reservations filter** — `gallPast` filter expanded to include items where `Active_choice.Value` is blank or `"false"`.
- **Canvas app `Reservation` screen labels** — Comprehensive relabeling: title → "Reservation Details"; name label → "EHRM Training Description" (Bold); floor label → "Location (Desk/Room/Building/Division):"; map label → "Start Date/Time"; description label → "Additional Comments/Notes:".
- **Canvas app `Confirm` screen** — `Container2` upgraded to 6×6 layout grid; `Gallery3_1` template size 22→175px; `TextCanvas7_4` renders combined training category + location.
- **Canvas app `scrn_WeeklyCal` + `scrn_MoCalendar`** — Containers updated to 6×6 grid layout.
- **Canvas app `scrn_MoCalendar` — Daily button** — `OnSelect` updated from `Navigate(scrn_WeeklyCal_1)` → `Navigate(scrn_DailyCal)`.
- **Canvas app platform format** — `FormatVersion` 0.24→0.30, `DocVersion` 1.347→1.349, `MinVersionToLoad` 1.331→1.349. Preview flags `commentgeneratedformulasv2`, `enablecreateaformula`, `enablesaveloadcleardataonweb` all toggled `false`→`true`.
- **`src/powerApps/README.md`** — Complete rewrite for v0.3.4: full screen inventory table (21 screens), all 8 change areas documented, screenshots table, connector/platform diff tables, component version history.
- **`README.md`** (root) — Version badge v0.3.2→v0.3.4; project release 2026-07-07→2026-07-09; Canvas app v0.0.2→v0.3.4.
- **`VERSION`** — 0.3.2→0.3.4.
- **`docs/PROJECT_STATUS.md`** — Status summary and release history updated for v0.3.4.
- **`assets/screenshots/`** — All 19 files renamed from `v0.2.7_*` to `v0.3.4_*` prefix.
- **`src/solution.xml`** — Completely corrected from an unrelated Employee Recognition project placeholder to the correct EHRM Training & Booking App content: `UniqueName` → `EHRMTrainingBooking`; `LocalizedName` → "578 EHRM Training & Booking App"; `Version` → 0.3.4; Canvas app schema → `vah_EHRMTrainingBookingApp`; Power Automate flow → `vah_AppUserList`; connections → SharePoint, Outlook, O365Users (Teams and Approvals removed); environment variables → `vah_SharePointSiteUrl`, `vah_NotificationEmailFrom`, `vah_BookingHorizonDays`.
- **`.github/ISSUE_TEMPLATE/pull_request-TEMPLATE.md`** — Substantially rewritten from a generic GitHub checkbox-style template to match the v0.3.4 PR narrative style: Summary paragraph, "Changes at a glance" table, numbered detailed breakdown sections, Known Issues block, and artifact-level verification checklist.
- **`.github/ISSUE_TEMPLATE/release_notes-TEMPLATE.md`** — Substantially updated from a generic Added/Changed/Fixed structure to match the v0.3.4 detailed release notes style: metadata block, Executive Summary with numbered change area list, per-area narrative sections with before/after tables and formula code blocks, Upgrade Notes callout, Known Issues block, and Component Baselines table.

### Removed

- **Canvas app `scrn_WeeklyCal_1` screen** — Removed and replaced by `scrn_DailyCal`.
- **Canvas app legacy Outlook actions** — `V4CalendarGetItems` and `CalendarGetTables_V2` removed from connector manifest (deprecated).

### Notes

- Release type: **Feature** — First major Canvas app functional update since v0.0.2.
- Canvas app component version: v0.0.2 → **v0.3.4** (now aligned with project release versioning).
- `AppUserList` flow baseline remains v0.1.0 (unchanged).
- SharePoint schema unchanged — new RBAC requires `DeskAccessControl` list's `AccessLevel_Text` column to be populated per-user for full role enforcement.

---

## [0.3.2] - 2026-07-07

### Fixed

- **`release.yml`** — added `GH_HOST` and `--repo` flags for GHES compatibility (would have failed with 401 on first tag push).
- **`version-bump.yml`** — added `GH_HOST` and `--repo` flags for GHES compatibility (would have failed with 401 on first version bump).
- **`pr-auto-setup.yml`** — disabled Copilot review job (not available on GHES; was producing a misleading red X on every PR).

### Notes

- Release type: Patch
- Canvas app baseline remains v0.0.2
- `AppUserList` flow baseline remains v0.1.0

---

## [0.3.1] - 2026-07-07

### Added

- **`src/scripts/pwsh/powerapps-web.ps1`** — Power Apps web development workflow helper script with commands for packaging (.msapp), opening the Power Apps portal, opening source in VS Code, and showing development status.

### Notes

- Release type: Patch
- Canvas app baseline remains v0.0.2
- `AppUserList` flow baseline remains v0.1.0

---

## [0.3.0] - 2026-07-07

### Added

- **`VERSION` file** — single source of truth for the project-wide SemVer number, read by all workflows and scripts.
- **`.github/labeler.yml`** — label-to-path mapping config for the Labeler workflow (moved from `.github/workflows/` to the correct location).
- **New workflow: `pr-auto-setup.yml`** — auto-assigns PRs, posts contextual review checklist, requests Copilot code review.
- **New workflow: `version-bump.yml`** — manual-trigger workflow that scaffolds a new version: updates VERSION, README, CHANGELOG, PROJECT_STATUS, creates release notes templates, and opens a draft PR.
- **New workflow: `repo-lint.yml`** — validates repo structure (required files, component READMEs, VERSION/badge sync, JSON integrity, file placement).
- **New workflow: `pr-security-scan.yml`** — scans PRs for GUIDs, SharePoint URLs, VA emails, secrets, and SSN-like patterns in source files and CSVs.
- **New workflow: `release.yml`** — auto-creates GitHub Releases when a `v*` tag is pushed, using pre-written release notes.
- v0.3.0 release drafts: [docs/release-notes/v0.3.x/v0.3.0/](docs/release-notes/v0.3.x/v0.3.0/)

### Changed

- **GitHub Actions/workflows fully overhauled** — removed 2 unused workflows (`greetings.yml`, `summary.yml`), re-enabled and enhanced all remaining workflows with proper triggers, updated action versions, and path corrections.
- **`label.yml`** — upgraded `actions/labeler` from v4 to v5, added proper `pull_request_target` event types.
- **`powerplatform-ci.yml`** — added Canvas app JSON validation (all files, not just manifest), added Power Automate flow JSON validation, fixed solution path from `src/solutions/` to `config/solutions/`, added `pull_request` trigger, added path filters.
- **`stale.yml`** — tuned for solo developer: 90-day stale window (was 30), 30-day close (was 14), weekly schedule (was daily), exempt `in-progress`/`pinned`/`blocked` labels, upgraded `actions/stale` from v5 to v9.
- **`.github/labeler.yml`** — added `scripts`, `release` labels; split `repo-hygiene` from `scripts`.
- **All workflow files** — added comprehensive commented-out educational documentation headers and inline annotations.
- **`PULL_REQUEST_TEMPLATE.md`** — moved from `.github/ISSUE_TEMPLATE/` to `.github/` (correct location for GitHub to auto-populate PR descriptions).

### Removed

- **`greetings.yml`** — first-interaction greeting (no value for solo developer; `actions/first-interaction@v1` is archived).
- **`summary.yml`** — AI issue summarization (requires GitHub Models; summarizes your own issues back to you).

### Fixed

- **`.github/labeler.yml`** location — moved from `.github/workflows/` to `.github/` where `actions/labeler@v5` expects it.
- **`.github/PULL_REQUEST_TEMPLATE.md`** location — moved from `.github/ISSUE_TEMPLATE/` to `.github/` where GitHub expects it.
- **`powerplatform-ci.yml`** solution path — changed `src/solutions/EHRMTrainingBooking` to `config/solutions/EHRMTrainingBooking` matching actual repo layout.

### Notes

- Release type: Feature
- This release adds significant CI/CD automation but makes no functional changes to the Canvas app or Power Automate flows.
  - Canvas app baseline remains v0.0.2 (see [src/powerApps/README.md](src/powerApps/README.md))
  - `AppUserList` flow baseline remains v0.1.0 (see [src/powerAutomate/AppUserList/README.md](src/powerAutomate/AppUserList/README.md))

---

## [0.2.1] - 2026-07-07

### Changed

- **`docs/PROJECT_STATUS.md`** — comprehensive update to reflect current project state:
  - Updated status summary from v0.1.1 to v0.2.1 with release history table covering all releases.
  - Expanded repository contents and exclusions documentation.
  - Enriched data model section with screen count and connectors/data sources.
  - Added `.gitignore` verification step to release readiness checklist.
  - Extended roadmap with user guide and additional flow goals.
- **`README.md`** — updated version badge and current version to v0.2.1.

### Added

- v0.2.1 release drafts: [docs/release-notes/v0.2.x/v0.2.1/](docs/release-notes/v0.2.x/v0.2.1/)

### Notes

- Documentation-only patch release; no functional changes to the Canvas app or Power Automate flows.
  - Canvas app baseline remains v0.0.2 (see [src/powerApps/README.md](src/powerApps/README.md))
  - `AppUserList` flow baseline remains v0.1.0 (see [src/powerAutomate/AppUserList/README.md](src/powerAutomate/AppUserList/README.md))

---

## [0.2.0] - 2026-07-07

### Added

- PR template: [.github/PULL_REQUEST_TEMPLATE.md](.github/PULL_REQUEST_TEMPLATE.md) — now tracked (was previously excluded by an overly broad `*_temp*` gitignore pattern).
- Release notes template: [docs/release-notes/RELEASE_TEMPLATE.md](docs/release-notes/RELEASE_TEMPLATE.md) — now tracked (same root cause).
- v0.2.0 release drafts: [docs/release-notes/v0.2.x/v0.2.0/](docs/release-notes/v0.2.x/v0.2.0/)

### Changed

- **`.gitignore` rewrite** — restructured and corrected:
  - Removed overly broad `*_temp*` / `*temp_*` patterns that were incorrectly hiding `*_TEMPLATE*` files.
  - Removed `.gitattributes` and `.editorconfig` from ignore list (these are team-shared configs and should be tracked).
  - Consolidated redundant rules (`/archive/` + `/archive/**` → `/archive/`; `**/*.bak` + `*.bak` → `**/*.bak`).
  - Added missing common patterns: `~$*` (Office temp-lock files), `**/*.log`, `*.swp`, `*.swo`, `*.tmp`.
- **`.vs/` folder removed from tracking** (9 files) — Visual Studio IDE cache, index, and SQLite files are machine-specific and should never be in a public repository.
- **`tmp/` folder removed from tracking** (8 files) — temporary scratch/probe files are developer-only local artifacts.
- **`.github/copilot-instructions.md`** — updated Copilot agent guidance:
  - Added explicit PowerShell terminal `^U` workaround documentation for new-terminal initialization.
  - Re-enabled previously disabled "Releases, Tags, and Release Notes" guidance section.
  - Updated folder structure references to include `archive/` and `tmp/` conventions.
- **`.vscode/578-EHRM-TrainingSchedulerApp.code-workspace`** — enriched workspace configuration:
  - Added workspace folder display name.
  - Added editor settings (`trimTrailingWhitespace`, `insertFinalNewline`, `formatOnSave`).
  - Added `files.exclude` visibility rules for `.cache` and `dist`.
  - Added GitHub authentication settings.
  - Added recommended extensions list (Copilot, PowerShell, Power Platform, etc.).
  - Embedded PAC CLI task definitions directly in the workspace file.

### Fixed

- `.github/PULL_REQUEST_TEMPLATE.md` and `docs/release-notes/RELEASE_TEMPLATE.md` are now visible on the public repository (previously hidden by the `*_temp*` gitignore bug).
- `.vs/` IDE cache files no longer pollute the public repository history.
- `tmp/` scratch files no longer appear in the public repository.

### Notes

- This release is focused on repository hygiene, developer tooling, and gitignore correctness; no functional changes to the Canvas app or Power Automate flows.
  - Canvas app baseline remains v0.0.2 (see [src/powerApps/README.md](src/powerApps/README.md))
  - `AppUserList` flow baseline remains v0.1.0 (see [src/powerAutomate/AppUserList/README.md](src/powerAutomate/AppUserList/README.md))

---

## [0.1.1] - 2026-05-28

### Added

- Release readiness and public-facing documentation:
  - [docs/PROJECT_STATUS.md](docs/PROJECT_STATUS.md)
  - v0.1.1 release drafts: [docs/release-notes/v0.1.x/v0.1.1/](docs/release-notes/v0.1.x/v0.1.1/)
- Canonical runbook documentation under [config/](config/):
  - [config/architecture/ARCHITECTURE.md](config/architecture/ARCHITECTURE.md)
  - [config/runbooks/ALM-RUNBOOK.md](config/runbooks/ALM-RUNBOOK.md)

### Changed

- Updated public “start here” docs and links:
  - [README.md](README.md)
  - Release notes template: [docs/release-notes/RELEASE_TEMPLATE.md](docs/release-notes/RELEASE_TEMPLATE.md)
- Updated GitHub community health files for public use:
  - Security policy: [.github/SECURITY.md](.github/SECURITY.md)
  - Contributing guide: [.github/CONTRIBUTING.md](.github/CONTRIBUTING.md)
  - PR template: [.github/PULL_REQUEST_TEMPLATE.md](.github/PULL_REQUEST_TEMPLATE.md)
  - Issue templates: [.github/ISSUE_TEMPLATE/](.github/ISSUE_TEMPLATE/)
- Updated PAC task paths to match current canonical unpack locations:
  - [.vscode/tasks.json](.vscode/tasks.json)

### Fixed

- Removed stale placeholder references (unrelated project/version text) from v0.1.1 release drafts and templates.
- Corrected documentation links after reorganizing canonical doc locations.

### Notes

- This release is focused on documentation + repository alignment; no functional changes are intended to the Canvas app or `AppUserList` flow.
  - Canvas app baseline remains v0.0.2 (see [src/powerApps/README.md](src/powerApps/README.md))
  - `AppUserList` flow baseline remains v0.1.0 (see [src/powerAutomate/AppUserList/README.md](src/powerAutomate/AppUserList/README.md))

---

## [0.1.0] - 2026-05-27

### Added

- Release draft templates under [docs/release-notes/](docs/release-notes/).

### Changed

- Power Automate: `AppUserList` flow updated to v0.1.0 (see [src/powerAutomate/AppUserList/README.md](src/powerAutomate/AppUserList/README.md)).

### Fixed

- Broken documentation links and stale path references.
- Invalid JSON in VS Code workspace config.

---

## [0.0.2] - 2026-01-02

### Added

- Canvas app v0.0.2 unpacked source under `src/powerApps/.unpacked/` (pack/unpack artifact is a local `.msapp`, git-ignored).

### Changed

- SharePoint list bindings and screen behavior improvements (see [src/powerApps/README.md](src/powerApps/README.md)).

### Validation

- Manual smoke test: submit reservation requests and verify persistence in SharePoint.

---

## [0.0.1] - 2025-12-31

### Added

- Initial repository baseline:
  - Unpacked Canvas app source under `src/powerApps/.unpacked/`
  - Unpacked Power Automate sources under `src/powerAutomate/`
  - Sanitized SharePoint sample CSVs under `src/sharePoint/`
- VS Code task scaffolding for common Power Platform CLI (`pac`) operations.

### Notes

- Unpacked artifacts may include environment-specific IDs/URLs/emails; sanitize before broad sharing.

<!-- Version compare links (Keep a Changelog). Resolve once the matching vX.Y.Z tags exist on origin. -->
[Unreleased]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v1.2.6...HEAD
[1.2.6]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v1.1.20...v1.2.6
[1.1.20]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v1.0.12...v1.1.20
[1.0.12]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.12.3...v1.0.12
[0.12.3]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.12.2...v0.12.3
[0.12.2]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.9.26...v0.12.2
[0.9.26]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.8.16...v0.9.26
[0.8.16]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.3.8...v0.8.16
[0.3.8]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.3.7...v0.3.8
[0.3.7]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.3.5...v0.3.7
[0.3.5]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.3.4...v0.3.5
[0.3.4]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.3.2...v0.3.4
[0.3.2]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.3.1...v0.3.2
[0.3.1]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.3.0...v0.3.1
[0.3.0]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.2.1...v0.3.0
[0.2.1]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.2.0...v0.2.1
[0.2.0]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.1.1...v0.2.0
[0.1.1]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.1.0...v0.1.1
[0.1.0]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.0.2...v0.1.0
[0.0.2]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/compare/v0.0.1...v0.0.2
[0.0.1]: https://va.ghe.com/software/578-EHRM-TrainingSchedulerApp/releases/tag/v0.0.1

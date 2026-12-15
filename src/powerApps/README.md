# Power Apps — Canvas App (`578-EHRM-Training-App`)

The **578 EHRM Training App** is a responsive, mobile-first Power Apps **canvas app** that lets
staff at a VA hospital self-register (or be registered by a POC/supervisor) for **EHRM "Learning Lab"
training sessions** and reserve the physical/virtual desks used to run them. It is the primary
user-facing component of this solution and orchestrates the SharePoint lists, Power Automate flows, and
Power BI reporting documented elsewhere in this repository.

> **Current release:** `v1.8.7` (public) — see the `v1.3.5 → v1.8.7` analysis set:
> [`v1.8.7_diffAnalysis.md`](v1.8.7_diffAnalysis.md) (technical),
> [`v1.8.7_changeSummary.md`](v1.8.7_changeSummary.md) (functional),
> [`v1.8.7_knownIssues.md`](v1.8.7_knownIssues.md), and
> [`v1.8.7_recommendations.md`](v1.8.7_recommendations.md). The prior `v1.3.5_*` analysis set and the v1.3.5
> unpacked source are retained as history under `archive/src/powerApps/v1.3.x/v1.3.5/` *(local-only, not published)*.
> The packaged export lives in [`.msapp/`](.msapp/) (`v1.8.7_578EHRMTrainingApp.msapp`).
>
> ℹ️ **Version note:** the app is internally consistent at `v1.8.7` — `varRepoVersion`, manifest
> `AppDescription`, the `.msapr` bundle, and the tracked `.msapp` package all read `1.8.7`. The project-wide
> `VERSION` was aligned to `1.8.7` to match this component version.
>
> 🚧 **Release v1.8.40: live app ahead of the tracked export (2026-12-15).** Coauthoring edits took the
> live app from v1.8.7 to **v1.8.40**:
> - deep-link / timezone match fix;
> - `scrnHtmlRegistration` and `scrnHtmlSuccess` redesigns, people pickers, *NOT SUBMITTED YET* final step and submit spinner;
> - **shared classroom seats** across all roles, written to every `User_MasterScheduleList` role row on submit and on every cancel button (`MyAppts`, `Reservation`);
> - failure pop-up and red cards for full sessions;
> - debug panels and DEV test buttons;
> - a 14-step illustrated Help screen.
>
> It is **not exported yet**: save/publish in Studio, export the `.msapp` to [`.msapp/`](.msapp/), and run
> `src/scripts/pwsh/powerPlatform/CLI-UnpackCanvasLayouts.ps1` (planned for the next release, v1.9.0 or v2.0.0). Until then the reviewable copies are the
> [`coauthoring/v1.8.40_*.pa.yaml`](coauthoring/) snapshots; see the `[1.8.40]` section of the root
> `CHANGELOG.md` for the change list and known issues.
>
> ⚠️ **Export gap:** the rebuilt Learning Lab registration screens kept in [`coauthoring/`](coauthoring/) are
> **not** in the v1.8.7 export — see [Learning Lab registration hand-off](#learning-lab-registration-hand-off-v187)
> below and [`v1.8.7_knownIssues.md`](v1.8.7_knownIssues.md) KI-01.

---

## What it does

- **Role-based home dashboard** — the menu and available screens are built at `App.OnStart` from the
  signed-in user's access level (`AppAdmin`, `Manager`, `ServiceChief`, `ProjectLeader`, `SuperUser`,
  `User`, `View-Only`, `AccessDenied`).
- **Self-service & proxy registration** — a user can register themselves, or a POC/supervisor can
  register a student *on their behalf* (the app safely re-targets the SharePoint writes and Outlook
  invite to the selected student).
- **Class / scenario picker** — reads the national EHRM **Learning Labs Library** (read-only SharePoint
  document library) for scenario materials, and (as of v1.3.5) sources the supervisor scheduling
  role/scenario/date pickers from the app-owned **`MasterScheduleList`** (text columns + active-session
  filter), superseding the earlier `Learning Lab Sessions` list usage.
- **Recurrence engine** — books a series of sessions across selected weekdays, writing one
  `Desk Reservations` row per occurrence and grouping them with a shared recurrence ID.
- **Calendar views** — custom **day / week / month** calendars with drill-in to reservation detail and
  a printable PDF view.
- **Outlook integration** — posts a calendar invite (`Office365Outlook.V4CalendarPostItem`) and a
  confirmation email on booking commit.
- **Desk / asset management** — admins manage bookable Desks/Rooms/Floors/Buildings.
- **User & access management** — admins manage `DeskAccessControl` (with rich Entra/Graph profile +
  manager-chain capture as of v1.3.5) and bulk-sync Super Users.

---

## Architecture & dependencies

The canvas app talks to **two** SharePoint environments plus Microsoft 365 connectors:

| Dependency | Purpose | Access |
|---|---|---|
| SharePoint site `…/HinesInformatics&AdvancedAnalytics/578_EHRM_TrainingApp` | The app's own lists: `Desk Reservations`, `DeskAccessControl`, `Desks`, `MasterScheduleList`, `SuperUserList`, `backupList_DeskReservations` | Read/Write |
| SharePoint site `…/vacoehrmioeue/Sandbox` | National EHRM reference data — **`Learning Labs Library`** document library (scenario/class picker) and `Learning Lab Sessions` *(usage being deprecated in favor of `MasterScheduleList`)* | Read-only |
| `Office365Users` connector | Signed-in identity, user profile, manager lookup, people search | Read |
| `Office365Outlook` connector | Calendar invite + confirmation email on booking | Write |
| Power BI (GOV cloud embed) | Embedded dashboard on the printable `Screen1` *(re-pointed to a new report in v1.3.5)* | Read |

> **Removed in v1.3.5:** the Microsoft Teams connector (declared but never wired in v1.1.20) was removed
> from the app's connections and data sources.

> The canvas app does **not** call any Power Automate cloud flow directly. The companion flows in
> [`../powerAutomate/`](../powerAutomate/) run independently and are linked by data/email.

See [`../sharePoint/README.md`](../sharePoint/README.md) for the list schemas and
[`../powerAutomate/README.md`](../powerAutomate/README.md) for the flows.

---

## Folder contents

```
src/powerApps/
├── .msapp/        — packaged canvas app (import this into Power Apps Studio): v1.8.7_578EHRMTrainingApp.msapp
├── .unpacked/     — pac-unpacked source:
│                     layoutSourceCode/ (source-code layout: Src/*.pa.yaml + *.msapr bundle) — tracked for v1.8.7
│                     layoutDefault/    (classic .fx.yaml, DataSources, pkgs, CanvasManifest.json) — tracked;
│                                       for v1.8.7 produced by CLI-UnpackCanvasLayouts.ps1 (PA3999; see "Unpacking")
│                     layoutExperimental/ (optional, untracked review copy; same workaround)
├── .zip/          — legacy/full export bundle (git-ignored *.zip)
├── .local/        — developer-only scratch (git-ignored): formula snapshots, proposed content, notes
├── coauthoring/   — reference snapshots of source edited live through coauthoring (pending hand-off screens)
├── README.md
├── v1.8.7_diffAnalysis.md        — technical diff (v1.3.5 → v1.8.7)
├── v1.8.7_changeSummary.md       — functional summary
├── v1.8.7_knownIssues.md         — bugs, risks, follow-ups (with v1.3.5 reconciliation)
└── v1.8.7_recommendations.md     — roadmap for next versions
```

Screen logic lives in `.unpacked/layoutSourceCode/Src/*.pa.yaml` (one file per screen, plus `App.pa.yaml`
and `_EditorState.pa.yaml`); shared components (nav `Tabs`/`Tabs_3`, `Calendar`, `Preloader`) in
`.unpacked/layoutSourceCode/Src/Components/`. Data-source bindings, connector definitions, control
packages, and the App Checker SARIF are only in the classic layout (`layoutDefault/`, regenerated for v1.8.7
with the PA3999 workaround below). The prior-cycle
`v1.3.5_*` analysis docs and v1.3.5 unpacked source are archived under `archive/src/powerApps/v1.3.x/v1.3.5/`
*(local-only, not published)*.

### Unpacking (and the `PA3999 modernDataGrid` error)

`pac canvas unpack` (pac 2.12.2) unpacks the v1.8.7 `.msapp` only with `--layout SourceCode`. Omitting
`--layout` (which defaults to the classic/Experimental serializer) or passing `--layout Experimental` fails
with `PA3999: Unable to parse template file modernDataGrid`. Cause: the `modernDataGrid` 1.8.0 control
template that Studio embeds in the `.msapp` (`References/Templates.json`) declares seven properties twice
(`Items`, `Pagination`, `PageSize`, `DelegateSearch`, `CurrentPage`, `ItemsCount`, `AllItemsLoaded`) — one copy
`enabledForFeatureGate` and one `disabledForFeatureGate="Controls.ModernDataGridPagination"`. The classic
serializer stores template properties in a dictionary and throws on the duplicate key; the SourceCode
serializer does not read the template that way, so it succeeds.

Workaround: [`CLI-UnpackCanvasLayouts.ps1`](../scripts/pwsh/powerPlatform/CLI-UnpackCanvasLayouts.ps1) copies
the `.msapp` to a temp folder, removes only the disabled-gate duplicates from the copy, and unpacks the
requested layouts (the original `.msapp` is never modified):

```powershell
# All three layouts into src/powerApps/.unpacked/layout{SourceCode,Default,Experimental}
.\src\scripts\pwsh\powerPlatform\CLI-UnpackCanvasLayouts.ps1 -Overwrite
```

The tracked `layoutDefault/` for v1.8.7 was produced this way (`-Layout Default`); `layoutExperimental/` is
not tracked (run `-Layout Experimental` when you need a review copy, then delete it before committing).

> ⚠️ The patched classic/Experimental output is **read-only reference** (DataSources, connectors, schema,
> SARIF). Never `pac canvas pack` it — its embedded `modernDataGrid` template is missing the
> disabled-gate property variants Studio expects. Import the original `.msapp` into Studio instead. The
> SourceCode output is byte-identical to a plain `pac canvas unpack --layout SourceCode`.

---

## Learning Lab registration hand-off (v1.8.7)

The Learning Lab class registration page ([`docs/index.html`](../../docs/index.html), published on GitHub Pages)
lets an employee pick a role and up to 6 sessions, then opens this app with one numbered set of URL parameters
per session (`n`, `sc`, `role`, `d`, `st`, `et`, … with `_2` … `_6` suffixes; `src=html`).

**In the v1.8.7 export (tracked source):**

- **`App.OnStart`** (new section 7) reads the parameters into `gblHtml*` globals and the `colHtmlSessions`
  collection (max 6), and `App.StartScreen` opens **`scrnHtmlRegistration`** when `src=html` (otherwise
  `Dashboard`).
- The exported **`scrnHtmlRegistration`** is a large form-based screen (377 controls, `Bn_*` names, 67 typed
  data cards, modern attachments) that builds `colHtmlSessionsEnriched` in `OnVisible` and navigates to
  `scrnHtmlSuccess` (4 controls) or `Dashboard`. It has App Checker errors, including `ErrNavigateNotAllowed`
  in `OnVisible`.
- Earlier attempts **`Screen2`** (opened from `Dashboard` when a `sc` parameter is present; references an
  undefined `colDL`), **`scrn_UserRegistration`**, and **`MainScreen1`** are still in the app.

**Pending — rebuilt through a coauthoring session, NOT in the v1.8.7 export** (reference copies in
[`coauthoring/`](coauthoring/)); the rest of this section describes that pending design:

- **`scrnHtmlRegistration`** (rebuilt) shows the student and manager (Office 365 Users), then one card
  per requested session — class, Day 1 / Day 2 badge, date and time, location, open seats, description from
  `MasterScheduleList`, and a warning when the session is already booked, full or inactive, or no longer on the
  schedule (those sessions are skipped). **Remove** drops a session; for multi-day classes it drops every day.
  The student accepts the Learning Lab requirements (Sandbox access, map, materials, support contacts) before
  **Submit** is enabled. Users with `AccessDenied` cannot submit.
- **Submit** writes one `Desk Reservations` row per eligible session using the same columns and time-text
  conventions as `Confirm`, mirrors it to `backupList_DeskReservations`, and updates `MasterScheduleList`
  capacity (taken + 1, available, `sessionActive_text = "FULL"` when the room fills). Success opens
  **`scrnHtmlSuccess`** (rebuilt: confirmation, *Back to schedule*, *My appointments*, *Training App home*, help
  links); a failure shows an error and keeps the list.
- The session notes also describe deleting `Screen2`, `scrn_UserRegistration`, and `MainScreen1`, and clearing
  every compile error (143 → 0), including replacing the undefined `var_activeReservationsCurrentQTY_number`
  in `Confirm`, `Confirm_1`, and `Success`, the `'Master Schedule List'` name in `ManageSchedule_1`, and the
  `POCSUPERVISOR` people-picker `mail` → `Email` field. **None of these fixes are in the v1.8.7 export**
  (`BindingErrorCount` is 153 there).

> **Maintainer follow-up:** open the live app in Studio and confirm whether it contains the rebuilt screens.
> If it does, save, publish, re-export, and re-run the diff; if it does not, re-apply the
> [`coauthoring/`](coauthoring/) snapshots (or decide to keep the exported design). See
> [`v1.8.7_recommendations.md`](v1.8.7_recommendations.md) R-01.

---

## Importing this app into your own VA hospital environment

1. **Prerequisites**
   - A Power Platform environment in the **US Gov (GCC High/DoD)** cloud with Power Apps + Power Automate.
   - SharePoint Online sites for the app's lists (recreate the schemas from
     [`../sharePoint/`](../sharePoint/)).
   - Connections for **SharePoint**, **Office 365 Users**, and **Office 365 Outlook**.
2. **Recreate the SharePoint lists** (`Desk Reservations`, `DeskAccessControl`, `Desks`,
   `MasterScheduleList`, `SuperUserList`, `backupList_DeskReservations`) using the column definitions in
   [`../sharePoint/`](../sharePoint/). **v1.3.5 note:** ensure `MasterScheduleList` includes the new
   `scenarioDescription_multitext` column and the `_text` scheduling columns
   (`RoleName_text`, `ScenarioName_text`, `TrainingCombinedDateTime_text`, `LocationCombined_text`,
   `sessionActive_text`). **v1.8.7 note:** the app also reads/writes the capacity columns
   (`RoomCapacityMax_number`, `RoomCapacityTaken_number`, `RoomCapacityAvailable_number`, `RoleQTY_number`),
   and the connector metadata now includes `NationalEHRM_ChangeConsultant_person` and
   `VirtualEvent_TeamsLink_url` on `MasterScheduleList` — none of these are in the `src/sharePoint/` schema yet.
3. **Import the app** — in Power Apps Studio, *Apps → Import canvas app* and select the `.msapp` in
   [`.msapp/`](.msapp/) (or import the managed solution from [`../solution.xml`](../solution.xml)).
4. **Re-point the data sources** — update every SharePoint data source to *your* site collection and
   list GUIDs. Search `.unpacked/` for `dvagov.sharepoint.com/sites/…` and the tenant/environment GUIDs
   and replace them with your own (see the environment table in the root
   [`README.md`](../../README.md)). **Also re-point the `Screen1` Power BI embed** (workspace/dashboard/tile IDs).
5. **Set access levels** — add yourself to `DeskAccessControl` with `AccessLevel_Text = "AppAdmin"`, then
   manage other users from the in-app **Users** screen.
6. **Deploy the companion flows** from [`../powerAutomate/`](../powerAutomate/) and (optionally) the Power
   BI reports from [`../analytics/powerBI/`](../analytics/powerBI/).

> ⚠️ **Sanitize before reuse.** The unpacked source contains this hospital's site URLs, tenant/environment
> GUIDs, Power BI embed IDs, and some VA email addresses in developer comments (including a commented-out
> impersonation line in `App.OnStart` — see `v1.8.7_knownIssues.md` KI-08). Replace all environment-specific
> values and remove stray emails before publishing or deploying.

---

## Role-based access (RBAC) summary

`App.OnStart` resolves the signed-in user against `DeskAccessControl`, defaulting **everyone with network
access to `User`** and self-provisioning a new access row (6-month window) when none exists. The
`colMenu` collection is then built with a `Switch(true, …)` so the navigation always renders even while
data loads.

| Role | Home | My Items | Manage Desks | Manage Users | Help | New (register) |
|---|:--:|:--:|:--:|:--:|:--:|:--:|
| `AppAdmin` / `Manager` / `ServiceChief` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `ProjectLeader` | ✅ | ✅ | ✅ | — | ✅ | ✅ |
| `User` / `SuperUser` | ✅ | ✅ | — | — | ✅ | ✅ |
| `View-Only` | ✅ | ✅ | — | — | ✅ | — |
| `AccessDenied` | ✅ | — | — | — | ✅ | — |

---

## Version history (component)

| Component version | Project release | Highlights |
|---|---|---|
| **v1.8.40** (live, export pending) | v1.8.40 | Coauthoring v1.8.9 → v1.8.40: deep-link match and Central-time fix; `scrnHtmlRegistration` redesign (agreement pop-up, people pickers, session cards, *NOT SUBMITTED YET* banner, submit spinner, DEV *Load 6 test sessions*); shared classroom seats across roles (seats taken = larger of active reservations across all roles and the list's highest Taken; submit and `btnConfirmDelete_1/2/6` write every `User_MasterScheduleList` role row via `Patch(…, ForAll(Filter(…)))`); `scrnHtmlSuccess` redesign with red failure cards and pop-up; 14-step illustrated Help screen; debug panels. Snapshots in [`coauthoring/`](coauthoring/). |
| v1.8.7 | v1.8.7 | Learning Lab Explorer deep link (`App.OnStart` section 7, `colHtmlSessions`, `App.StartScreen` → `scrnHtmlRegistration`); 8 new screens (`scrnHtmlRegistration`, `scrnHtmlSuccess`, `Screen2`, `scrn_UserRegistration`, `MainScreen1`, `ManageSchedule`, `ManageSchedule_1`, `Confirm_1`); `MasterScheduleList` room-capacity tracking on `POCSUPERVISOR` (overbooked popup, admin bypass), `Confirm`/`Success` (capacity patch) and `MyAppts` (capacity restore on cancel); manager-lookup fallback chain; 7 new modern control packages; unused Office 365 Groups connector added. Regressions: `BindingErrorCount` 3 → 153, App Checker 1075 → 1823; the coauthoring-rebuilt hand-off screens are **not** in this export. See [`v1.8.7_knownIssues.md`](v1.8.7_knownIssues.md). |
| v1.3.5 | v1.3.5 | Supervisor scheduling (`POCSUPERVISOR`) re-based from `Learning Lab Sessions` onto `MasterScheduleList` (new `scenarioDescription_multitext` column + in-app back-fill button); `Success` binding errors corrected (`BindingErrorCount` 24 → 3, closing v1.1.20 KI-02); richer Entra/Graph user + manager capture on `ManageUsers`; live Graph people-pickers; Microsoft Teams connector removed (KI-03 closed); `Screen1` Power BI dashboard re-pointed & re-enabled; app-wide classic → modern control migration (accessibility backlog noted). Archived under `archive/src/powerApps/v1.3.x/v1.3.5/` *(local-only)*. |
| v1.1.20 | v1.1.20 | Booking-commit refactor on `Confirm` (orchestrator + verification timer + both-lists fallback cascade); rebuilt Help screen; class picker re-pointed to Hines-scoped collections with `sessionActive_text` filter; control renames. Follow-ups: `BindingErrorCount` `0 → 24` on `Success` (fixed in v1.3.5); Teams placeholder (removed in v1.3.5). Archived under `archive/src/powerApps/v1.1.x/v1.1.20/` *(local-only)*. |
| v1.0.12 | v1.0.12 | Removed impersonation backdoor; RBAC default-to-`User`; single-student proxy registration; Learning Labs Library picker; binding errors 120 → 0; removed dead `CreateMeeting`/`Screen3`. |

## License

Apache 2.0 — see the root [`LICENSE`](../../LICENSE). Author: Kyle J. Coder, Edward Hines Jr. VA Hospital
(VISN 12).

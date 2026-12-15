<!--
   Copyright 2026-12-10 Coder, Kyle J. (github.com/KCoderVA)

   Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License. You may obtain a copy of the License at

       http://www.apache.org/licenses/LICENSE-2.0

   Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the License for the specific language governing permissions and limitations under the License.
-->

# Canvas app — coauthoring source snapshots (`src/powerApps/coauthoring/`)

Reference copies of canvas-app source that was edited **live** through a Power Apps Studio coauthoring
session (Canvas Authoring MCP) rather than through a `.msapp` export. They keep the change reviewable in
git until the next Studio export refreshes [`../.msapp/`](../.msapp/) and [`../.unpacked/`](../.unpacked/).

> These files are **not** imported or packed by any tool. The packaged app and the `pac`-unpacked source
> remain the canonical component source. Do not edit these snapshots to change the app; edit the app in
> Studio (or through a coauthoring session) and refresh them from a new sync.

## Files (live app v1.8.42, synced 2026-12-15; `App`, `scrnHtmlRegistration` and `MyAppts` refreshed after release v1.8.40)

| File | What it contains | In a Studio export yet? |
|---|---|---|
| [`v1.8.42_App.pa.yaml`](v1.8.42_App.pa.yaml) | `App` properties: `App.OnStart` (`varRepoVersion` = `1.8.42`, Learning Lab deep-link parameter parsing into `gblHtml*` globals and `colHtmlSessions`, Central-time handling) and `App.StartScreen` (opens `scrnHtmlRegistration` when `src=html`). | ❌ Not yet: export planned for the next release (v1.9.0 / v2.0.0). |
| [`v1.8.42_scrnHtmlRegistration.pa.yaml`](v1.8.42_scrnHtmlRegistration.pa.yaml) | Registration review screen. **Virtual (Microsoft Teams) classes** (building/room 888 or 999, or *Virtual* in the location) show *Virtual class - Microsoft Teams (join link emailed before class)* on the card; SUBMIT tags the reservation description and comments, the invite e-mail's location line and the Outlook location as virtual, with the `VirtualEvent_TeamsLink_url` link when the schedule row has one. Includes the agreement pop-up over the loading spinner and timer, and Employee / Manager people pickers. Session cards show open seats shared across roles: the larger of the active *Desk Reservations* count for that class and start time (all roles) and the highest Taken on its `User_MasterScheduleList` role rows. Also has the *NOT SUBMITTED YET* banner, the *SUBMIT n registration request(s) now* button, the submit spinner, a final seat check at SUBMIT that writes to every role row, the DEV *Load 6 test sessions* button, and the debug panel. | ❌ Not yet. |
| [`v1.8.40_scrnHtmlSuccess.pa.yaml`](v1.8.40_scrnHtmlSuccess.pa.yaml) | Confirmation screen: success / error outcome. Failed sessions are listed first as dark-red cards, with a failure pop-up (`conHtmlFailPop`, `varHtmlFailPopOpen`) and a red *Pick a different session* button. Also has the results spinner and timer and the two-column debug panel. | ❌ Not yet. |
| [`v1.8.42_MyAppts.pa.yaml`](v1.8.42_MyAppts.pa.yaml) | My Appointments: virtual reservations show *Virtual class - Microsoft Teams* instead of Room 888 / Building 888. *Confirm & Cancel* (`btnConfirmDelete_1`) sets `Active_choice` to false and gives one shared seat back on every role row of that class + start time. It falls back to legacy rows stored one hour later. | ❌ Not yet. |
| [`v1.8.40_Reservation.pa.yaml`](v1.8.40_Reservation.pa.yaml) | Reservation details: both cancel buttons (`btnConfirmDelete_2`, `btnConfirmDelete_6`) give the seat back the same way as `MyAppts`. | ❌ Not yet. |
| [`v1.8.40_ReleaseNotes.pa.yaml`](v1.8.40_ReleaseNotes.pa.yaml) | Help screen: 14-step illustrated user guide (`galHelpSteps`, `htmlHelpBody`, screenshots from GitHub Pages `userGuides/images/`), admin toggle, and `htmlText_releaseNotes` generated from the changelog. | ❌ Not yet. |

Each file starts with an Apache 2.0 header comment. Third-party e-mail addresses that appear in formulas or
commented developer lines were replaced with `first.last@va.gov` / `manager.name@va.gov` placeholders, so these
copies are **reference only**; the live app keeps the real values. The `Kyle.Coder@va.gov` developer gate on
the debug panels and DEV buttons is functional code and was left as is (remove it before production).

> ⚠️ **Export status (2026-12-15):** the live app is at **v1.8.40**, but the tracked `.msapp` and
> `../.unpacked/` are still the **v1.8.7** export. Until the app is exported and unpacked
> (`CLI-UnpackCanvasLayouts.ps1`), these snapshots are the only reviewable copy of the v1.8.9 → v1.8.40 work. The export is planned for the next release (v1.9.0 or v2.0.0).
> The v1.8.34 and v1.8.37 snapshots were moved to the git-ignored `archive/snapshots/2026-12-15/src/powerApps/coauthoring/`.

## How the hand-off works

1. An employee picks sessions on the Learning Lab class registration page
   ([`docs/index.html`](../../../docs/index.html), generated by
   [`buildLearningLabExplorer.py`](../../scripts/python/learningLabExplorer/buildLearningLabExplorer.py))
   adds them to **My Class List**, then selects **Proceed to Checkout ↗** (nothing is submitted yet; the page then clears the list). The page opens the app with one numbered parameter set per
   session (up to 6; multi-day classes send every day).
2. `App.OnStart` turns the parameters into globals and `colHtmlSessions`; `App.StartScreen` opens
   **`scrnHtmlRegistration`**.
3. `scrnHtmlRegistration.OnVisible` loads the student's and manager's Office 365 profiles, the student's
   existing reservations, and enriches each requested session with its `MasterScheduleList` row
   (matched on role, class name, and `TrainingCombinedDateTime_text`), its `Desks` row, and eligibility
   checks: already booked, session full, session inactive, or not found.
4. The screen lists every session as a card (class, day badge, date/time, location, open seats,
   description, and any warning). **Remove** drops a session (all days of a multi-day class together).
   The student must accept the Learning Lab requirements before **Submit** is enabled.
5. **Submit** (*SUBMIT n registration request(s) now*, with a spinner while saving) re-checks each session's
   shared seats, writes one `Desk Reservations` row per eligible session, mirrors it to
   `backupList_DeskReservations`, and updates **every** role row of that class + start time in
   `User_MasterScheduleList` (`RoomCapacityTaken_number`, `RoomCapacityAvailable_number`) with
   `Patch(…, ForAll(Filter(…)))`. It then opens **`scrnHtmlSuccess`**, which lists failed (full) sessions first
   in red and opens a pop-up asking the student to pick a different session.
6. Cancelling on `MyAppts` or `Reservation` sets `Active_choice` to false and gives the seat back on every
   role row of that session.

## Refreshing these snapshots

1. Connect a coauthoring session to the app and run `sync_canvas` into an **empty** scratch folder
   (never into this folder; the sync overwrites every file it writes).
2. Copy the changed screens (currently `App`, `MyAppts`, `Reservation`, `scrnHtmlRegistration`, `scrnHtmlSuccess`, and `ReleaseNotes`) here with the
   current project version prefix, re-add the header comment, and archive the previous copies under the
   git-ignored `archive/` folder first.
3. After the app is saved and published in Studio, export the `.msapp` and unpack it as described in
   [`../README.md`](../README.md); the snapshots can then be retired.

## Version history

| Version | Notes |
|---|---|
| v1.8.42 | Refreshed `App`, `scrnHtmlRegistration` and `MyAppts` (sync 2026-12-15): virtual Microsoft Teams class handling (card/appointment labels, reservation description and comments, invite and Outlook location, Teams link from `VirtualEvent_TeamsLink_url` when present). v1.8.40 copies of these three archived. |
| v1.8.40 | Refreshed all six changed screens from the live app (sync 2026-12-15): failure pop-up and red cards on `scrnHtmlSuccess`, seat give-back on every role row from the `MyAppts` and `Reservation` cancel buttons, and `Reservation` added. Apache header restored; v1.8.34 / v1.8.37 copies archived. |
| v1.8.37 | Added `App`, `scrnHtmlRegistration` and `MyAppts` from the live app (sync 2026-12-15): clearer final SUBMIT step, submit spinner, and room-wide shared seat counts on submit and cancel. Third-party e-mails replaced with placeholders. |
| v1.8.34 | Refreshed from the live app (sync 2026-12-11) after the v1.8.9 → v1.8.34 coauthoring work: deep-link/timezone match fix, `scrnHtmlRegistration` and `scrnHtmlSuccess` redesigns, people pickers, debug panels, and the illustrated Help screen. Adds `ReleaseNotes.pa.yaml`; third-party e-mails replaced with placeholders. |
| v1.8.7 | First snapshots: Learning Lab HTML hand-off (`App.OnStart` parameters, rebuilt `scrnHtmlRegistration` and `scrnHtmlSuccess`). File names and headers corrected from a mistaken `v1.3.9_` prefix; export-status column added after the v1.8.7 export showed the rebuilt screens are not in it. |

#   Copyright 2026-12-16 Coder, Kyle J. (github.com/KCoderVA)
#
#   Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License. You may obtain a copy of the License at
#
#       http://www.apache.org/licenses/LICENSE-2.0
#
#   Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the License for the specific language governing permissions and limitations under the License.
"""Build the redesigned Learning Lab master schedule workbook (.xlsx).

The workbook keeps every User_MasterScheduleList row (one per role per class session) and adds:
  * the role picker's topic / specialty columns (data/v*_roleTopics.csv + data/v*_roleTaxonomy.csv),
  * a Sessions sheet with ONE row per class session that owns the seat numbers, the Microsoft Teams
    link placeholder and the combined list of registered student e-mails,
  * a Registrations sheet (the append-only seat ledger, i.e. the Desk Reservations list) that every
    seat number is calculated from, so concurrent sign-ups never overwrite each other,
  * Roles, Topics, ColumnGuide and README sheets that explain the design and the app/flow changes.

Usage (from anywhere inside the repo):
    python buildMasterScheduleWorkbook.py                       # rebuild the rows from docs/index.html
    python buildMasterScheduleWorkbook.py --schedule <User_MasterScheduleList.csv>   # keep every CSV column as exported
    python buildMasterScheduleWorkbook.py --out <path.xlsx>

Requires openpyxl (pip install openpyxl).
"""
from __future__ import annotations

import argparse
import sys
from datetime import datetime
from pathlib import Path

try:
    from openpyxl import Workbook
    from openpyxl.formatting.rule import FormulaRule
    from openpyxl.styles import Alignment, Font, PatternFill
    from openpyxl.utils import get_column_letter
    from openpyxl.worksheet.datavalidation import DataValidation
    from openpyxl.worksheet.formula import ArrayFormula
    from openpyxl.worksheet.table import Table, TableFormula, TableStyleInfo
except ImportError:
    sys.exit("openpyxl is required: pip install openpyxl")

sys.path.insert(0, str(Path(__file__).resolve().parent))
from buildLearningLabExplorer import (  # noqa: E402
    DEFAULT_OUT, DEFAULT_TAXONOMY_DIR, build_data, data_from_html, find_repo_root, newest_versioned, read_csv,
)

OUT_FOLDER = r"src\sharePoint\list\users_MasterScheduleList"
OUT_NAME = "userMasterScheduleListRedesign.xlsx"
LEDGER_ROWS = 10000          # Registrations rows the seat formulas look at (250 sessions x 24 seats = 6,000 max)
NAVY, GOLD = "112E51", "FDB81E"

# Columns of the SharePoint list as defined in the canvas app (pkgs/TableDefinitions/MasterScheduleList.json).
ORIGINAL_COLUMNS = [
    "Title", "RoleName_text", "ScenarioName_text", "TrainingCombinedDateTime_text", "sessionActive_text", "RoleQTY_number",
    "LocationBuildingName_text", "LocationBuildingNumber_number", "LocationRoomName_text", "LocationRoomNumber_number",
    "RoomCapacityMax_number", "RoomCapacityAvailable_number", "RoomCapacityTaken_number", "LocationCombined_text",
    "TrainingStart_text", "TrainingEnd_text", "TrainingDate_text", "TrainingDate_date", "TrainingStartTime_text",
    "TrainingEndTime_text", "TrainingDuration_text", "TrainingDayOfWeek_text", "StudentEmail_text",
    *[f"CareTeam{n}_StudentEmail_text" for n in range(1, 11)], "CareTeam10_StudentEmail_text2", "RowNumber_number",
    "scenarioDescription_multitext", "VirtualEvent_TeamsLink_url", "NationalEHRM_ChangeConsultant_person",
]
# Role-row columns that become read-only copies of the session's single Sessions row.
MIRRORED = {
    "RoomCapacityMax_number": "SeatsMax_number",
    "RoomCapacityAvailable_number": "SeatsAvailable_number",
    "RoomCapacityTaken_number": "SeatsTaken_number",
    "VirtualEvent_TeamsLink_url": "VirtualEvent_TeamsLink_url",
}
NEW_ROLE_COLUMNS = ["SessionKey_text", "TopicPrimary_text", "TopicsAlsoListed_text", "JobFamily_text", "Specialty_text",
                    "CareSetting_text", "IsMostCommonRole_text", "PickThisIf_text", "SessionStatus_text",
                    "RegisteredStudentEmails_multitext"]

SESSION_COLUMNS = [
    ("SessionKey_text", 34), ("SessionNumber_number", 10), ("ScenarioName_text", 40), ("ClassName_text", 34),
    ("DayNumber_number", 9), ("DaysInClass_number", 9), ("MultiDayFirstSessionKey_text", 34), ("TrainingDate_date", 12),
    ("TrainingDayOfWeek_text", 11), ("TrainingStartTime_text", 11), ("TrainingEndTime_text", 11), ("TimeZone_text", 8),
    ("TrainingDurationMinutes_number", 10), ("LocationBuildingNumber_number", 10), ("LocationRoomNumber_number", 10),
    ("LocationCombined_text", 24), ("IsVirtual_text", 8), ("VirtualEvent_TeamsLink_url", 30), ("TeamsLinkStatus_text", 16),
    ("sessionActive_text", 9), ("SeatsMax_number", 9), ("SeatsHeld_number", 9), ("SeatsTaken_number", 9),
    ("SeatsAvailable_number", 9), ("SeatsWaitlisted_number", 10), ("SessionStatus_text", 12),
    ("RegisteredStudentEmails_multitext", 44), ("EligibleRoleCount_number", 9), ("EligibleRoles_multitext", 50),
    ("TopicsPrimary_multitext", 40), ("ClassDescription_multitext", 60),
]
REG_COLUMNS = [
    ("RegistrationId_number", 12), ("SessionKey_text", 34), ("studentEmail_text", 30), ("studentName_text", 22),
    ("reservationRole_text", 30), ("reservationScenario_text", 34), ("reservationStart_datetime", 17),
    ("RegistrationStatus_text", 14), ("SubmittedAt_datetime", 17), ("StatusChangedAt_datetime", 17),
    ("StatusReason_text", 30), ("ActiveSeatNumber_number", 10), ("CapacityCheck_text", 18),
]

COLUMN_GUIDE = [
    # list, column, SharePoint type, status, written by, notes
    ("User_TrainingSessions (new)", "SessionKey_text", "Single line of text (indexed, unique)", "New", "Import",
     "One key per class session: date, start time, room and class. Every other list points at it."),
    ("User_TrainingSessions (new)", "SessionNumber_number", "Number", "New", "Import", "Display order only."),
    ("User_TrainingSessions (new)", "ClassName_text / DayNumber_number / DaysInClass_number / MultiDayFirstSessionKey_text",
     "Text / Number", "New", "Import", "Multi-day classes: every day is its own session; Day 1's key links the days of one run."),
    ("User_TrainingSessions (new)", "VirtualEvent_TeamsLink_url", "Hyperlink", "Moved", "Staff / instructor",
     "Paste the Teams 'Join meeting' link once per session, closer to class. Blank = placeholder."),
    ("User_TrainingSessions (new)", "TeamsLinkStatus_text", "Calculated / view", "New", "Formula",
     "Needed (virtual, no link yet), Ready, or Not needed (in person). Use it as a 'links to create' view."),
    ("User_TrainingSessions (new)", "SeatsMax_number", "Number", "New", "Staff",
     "Room capacity. The ONLY seat number a person ever types."),
    ("User_TrainingSessions (new)", "SeatsHeld_number", "Number", "New", "Staff",
     "Seats kept back (instructors, VIPs, makeup). Replaces hand-editing Taken/Available."),
    ("User_TrainingSessions (new)", "SeatsTaken_number", "Number", "New", "Flow (recount)",
     "COUNT of Active registrations for the session. Recounted from the ledger, never +1."),
    ("User_TrainingSessions (new)", "SeatsAvailable_number", "Number", "New", "Flow (recount)", "Max - Held - Taken, never below 0."),
    ("User_TrainingSessions (new)", "SeatsWaitlisted_number", "Number", "New", "Flow (recount)",
     "Registrations that arrived after the room filled (race losers)."),
    ("User_TrainingSessions (new)", "SessionStatus_text", "Single line of text", "New", "Flow (recount)",
     "Open, Almost full (3 or fewer), Full, or Cancelled (sessionActive_text = false)."),
    ("User_TrainingSessions (new)", "RegisteredStudentEmails_multitext", "Multiple lines of text (plain)", "New",
     "Flow (recount)", "All Active student e-mails, '; ' separated, oldest first. Rebuilt from the ledger every time."),
    ("User_TrainingSessions (new)", "EligibleRoles_multitext / TopicsPrimary_multitext", "Multiple lines of text", "New",
     "Import", "Which EHRM roles may take the session and their role-picker areas."),
    ("User_MasterScheduleList (existing)", "All original columns", "(unchanged)", "Existing", "Import",
     "Still one row per role per session: who may take which session."),
    ("User_MasterScheduleList (existing)", "SessionKey_text", "Single line of text (indexed)", "New", "Import",
     "Links the role row to its one Sessions row."),
    ("User_MasterScheduleList (existing)", "TopicPrimary_text ... PickThisIf_text", "Single line of text", "New", "Import",
     "Role-picker area, job family, specialty, care setting, most-common flag and 'pick this if' text from the role taxonomy."),
    ("User_MasterScheduleList (existing)", "RoomCapacityMax/Available/Taken_number, VirtualEvent_TeamsLink_url",
     "Number / Hyperlink", "Changed", "Nobody (read-only copy)",
     "Copies of the Sessions row in this workbook. The app should read seats from Sessions and stop patching these."),
    ("User_MasterScheduleList (existing)", "SessionStatus_text, RegisteredStudentEmails_multitext", "Text", "New",
     "Nobody (read-only copy)", "Copies of the Sessions row, for views and Power BI only."),
    ("Desk Reservations (existing)", "reservationSessionKey_text", "Single line of text (indexed)", "New", "App (Submit)",
     "The session key the student registered for. Replaces matching on scenario + start time within 1 minute."),
    ("Desk Reservations (existing)", "RegistrationStatus_text", "Choice: Active, Waitlisted, Cancelled", "New",
     "App (Submit = Active), flow (Waitlisted), app/staff (Cancelled)",
     "Can replace Active_choice (true = Active, false = Cancelled)."),
    ("Desk Reservations (existing)", "ID, studentEmail_text, reservationRole_text, reservationScenario_text, reservationStart_datetime",
     "(unchanged)", "Existing", "App (Submit)", "Each Submit only CREATES rows here, so simultaneous users never collide."),
]


def readme_lines(source: str, rows: int, sessions: int) -> list[tuple[str, str]]:
    return [
        ("title", "Learning Lab master schedule - redesigned seat tracking"),
        ("", f"Built {datetime.now():%Y-%m-%d %H:%M} from {source}: {rows} role rows, {sessions} class sessions. "
             "Generated by src/scripts/python/learningLabExplorer/buildMasterScheduleWorkbook.py - rebuild instead of editing by hand."),
        ("h", "Sheets"),
        ("", "Sessions - NEW list (suggested name User_TrainingSessions): one row per class session. It alone owns SeatsMax, "
             "SeatsHeld, SeatsTaken, SeatsAvailable, the Teams link and the registered e-mails."),
        ("", "SessionRoles - your existing User_MasterScheduleList rows (one per role per session) with every original column, "
             "plus SessionKey_text and the role-picker topic columns. Its seat and Teams link columns are now copies of the Sessions row."),
        ("", "Registrations - the seat ledger: one row per student per session. In SharePoint this is your existing Desk Reservations "
             "list with two new columns (reservationSessionKey_text, RegistrationStatus_text). Type test rows here to watch the seat "
             "numbers, e-mail list and waitlist on Sessions update."),
        ("", "Roles / Topics - the 199 EHRM roles and the 16 role-picker areas. ColumnGuide - every new or changed column and who writes it."),
        ("h", "Why the current Submit causes seat errors"),
        ("", "Submit reads the live count, then patches RoomCapacityTaken/Available onto EVERY role row of the session (3 to 20+ rows). "
             "Two people submitting at the same moment both read 'live = 5' and both write 6, so one seat disappears (lost update). "
             "If a patch fails half-way, the role rows of one class disagree with each other. The same happens when two flows "
             "or a person editing the list overlap."),
        ("h", "The fix: count, don't increment"),
        ("", "1. One record per seat. Submit only CREATES a Desk Reservations row (Patch(..., Defaults(...))). Creates never conflict, "
             "however many people submit at once. No other list is patched by the app."),
        ("", "2. Seat numbers live once per session (Sessions), never on the role rows. SeatsTaken = COUNT of Active registrations "
             "with that SessionKey. Nobody types or adds +1 to it."),
        ("", "3. One flow keeps the stored numbers in step. Flow 'Learning Lab - Recount session seats': trigger 'When an item is "
             "created or modified' on Desk Reservations, Settings > Concurrency control ON, Degree of parallelism 1 (runs one at a "
             "time). It re-reads all Active registrations of that session (oldest ID first) and writes SeatsTaken, SeatsAvailable, "
             "SeatsWaitlisted, SessionStatus and RegisteredStudentEmails to the ONE Sessions row. A recount gives the same answer "
             "however often it runs, so retries, duplicates and out-of-order runs fix themselves."),
        ("", "4. The flow is also the referee for the last seat. Registrations beyond SeatsMax - SeatsHeld (by ID order = who "
             "submitted first) are set to Waitlisted and the student is e-mailed. A room can never be over-booked, even if 50 people "
             "click Submit at once. The ActiveSeatNumber / CapacityCheck columns on Registrations show this rule."),
        ("", "5. RegisteredStudentEmails is built by that flow, not appended by the app. If two apps appended at the same moment, both "
             "would read 'a; b' and write 'a; b; c' and 'a; b; d', and one student would vanish from the list."),
        ("", "6. Cancel = set RegistrationStatus_text to Cancelled (keep the row for audit). The flow recounts and frees the seat; it can "
             "also promote the oldest Waitlisted registration."),
        ("h", "Canvas app changes (when you are ready)"),
        ("", "Live seats (delegable once reservationSessionKey_text is indexed):  CountRows(Filter('Desk Reservations', "
             "reservationSessionKey_text = s.SessionKey && RegistrationStatus_text.Value = \"Active\"))"),
        ("", "Submit: keep the existing pre-check and Patch('Desk Reservations', Defaults('Desk Reservations'), rec) with "
             "reservationSessionKey_text: s.SessionKey and RegistrationStatus_text: {Value: \"Active\"} added to rec. "
             "DELETE the 'Seat bookkeeping' Patch(User_MasterScheduleList, ForAll(...)) block."),
        ("", "Seat max: LookUp(User_TrainingSessions, SessionKey_text = s.SessionKey) - SeatsMax_number minus SeatsHeld_number."),
        ("", "Success screen: re-read the student's Desk Reservations rows a few seconds after Submit; any row the flow marked "
             "Waitlisted is shown as 'Waitlisted - the class filled up' instead of confirmed."),
        ("h", "Load at full release (25-50 people at once)"),
        ("", "Creates are independent, so SharePoint takes them in parallel. The app shows seats from the ledger, so it is right even "
             "while the flow catches up. One recount takes a few seconds and covers every registration of that session, so a burst "
             "of 300 sign-ups clears in minutes. For a launch-day rush you can swap the trigger for a 2-minute Recurrence flow (also "
             "Degree of parallelism 1) that recounts only the sessions changed since its last run."),
        ("", "Index SessionKey_text (Sessions, User_MasterScheduleList), reservationSessionKey_text and RegistrationStatus_text "
             "(Desk Reservations) before the lists pass 5,000 items, so filters stay delegable and under the list view threshold."),
        ("h", "Importing"),
        ("", "Create User_TrainingSessions from the Sessions table (SharePoint: New list > From Excel). Add the new SessionRoles "
             "columns to User_MasterScheduleList (or re-import it). Formulas import as their current values. Do not import "
             "the Registrations sheet - it stands in for Desk Reservations."),
        ("", "Seat numbers in this file start empty (SeatsTaken 0). The first flow run per session recounts them from the real "
             "Desk Reservations rows."),
    ]


def session_key(s: dict) -> str:
    return f"{s['d']} {s['st']} | {s['loc']} | {s['sc']}"


def stamp(d: str, hm: str) -> datetime:
    return datetime.strptime(f"{d} {hm}", "%Y-%m-%d %H:%M")


def load_taxonomy_rows(root: Path, topics_arg: str | None, roles_arg: str | None):
    folder = root.joinpath(*DEFAULT_TAXONOMY_DIR.split("\\"))
    tp = Path(topics_arg) if topics_arg else newest_versioned(folder, "roleTopics.csv")
    rp = Path(roles_arg) if roles_arg else newest_versioned(folder, "roleTaxonomy.csv")
    if not tp or not rp or not tp.is_file() or not rp.is_file():
        sys.exit(f"Role taxonomy CSVs not found in {folder}.")
    topics = sorted(read_csv(tp, ("utf-8-sig", "cp1252")), key=lambda r: int(r["SortOrder"] or 0))
    roles = {r["RoleName_Official"].strip(): r for r in read_csv(rp, ("utf-8-sig", "cp1252"))}
    return topics, roles


def role_rows_from_page(data: dict) -> list[dict]:
    """Rebuild the User_MasterScheduleList rows (one per role per session) from the page's embedded data."""
    out, n = [], 0
    for s in data["sessions"]:
        start, end = stamp(s["d"], s["st"]), stamp(s["d"], s["et"])
        desc = (data["desc"].get(s["sc"]) or data["desc"].get(s["grp"]) or {}).get("t", "")
        for i in s["roles"]:
            n += 1
            row = {c: "" for c in ORIGINAL_COLUMNS}
            row.update({
                "Title": data["roles"][i], "RoleName_text": data["roles"][i], "ScenarioName_text": s["sc"],
                "TrainingCombinedDateTime_text": s["dt"], "sessionActive_text": "true", "RoleQTY_number": s["qty"],
                "LocationBuildingName_text": s["bn"], "LocationBuildingNumber_number": num(s["bnum"]),
                "LocationRoomName_text": s["rn"], "LocationRoomNumber_number": num(s["rnum"]),
                "LocationCombined_text": s["loc"],
                "TrainingStart_text": start.strftime("%m/%d/%Y %I:%M:%S %p"), "TrainingEnd_text": end.strftime("%m/%d/%Y %I:%M:%S %p"),
                "TrainingDate_text": start.strftime("%m/%d/%Y"), "TrainingDate_date": start,
                "TrainingStartTime_text": s["stx"], "TrainingEndTime_text": s["etx"],
                "TrainingDuration_text": f"{s['dur']} minutes", "TrainingDayOfWeek_text": s["dow"],
                "RowNumber_number": n, "scenarioDescription_multitext": desc,
            })
            out.append({"_sid": s["id"], "_role": data["roles"][i], **row})
    return out


def role_rows_from_csv(path: Path, data: dict) -> tuple[list[str], list[dict]]:
    """Every row and column of the real export, matched to its class session."""
    rows = read_csv(path, ("utf-8-sig", "cp1252"))
    by_key = {(s["sc"], s["d"], s["st"], s["et"], s["bnum"], s["rnum"]): s["id"] for s in data["sessions"]}
    out = []
    for r in rows:
        start = datetime.strptime(r["TrainingStart_text"].strip(), "%m/%d/%Y %I:%M:%S %p")
        end = datetime.strptime(r["TrainingEnd_text"].strip(), "%m/%d/%Y %I:%M:%S %p")
        k = (r["ScenarioName_text"].strip(), f"{start:%Y-%m-%d}", f"{start:%H:%M}", f"{end:%H:%M}",
             (r["LocationBuildingNumber_number"] or "").strip(), (r["LocationRoomNumber_number"] or "").strip())
        out.append({"_sid": by_key[k], "_role": r["RoleName_text"].strip(), **r})
    if any(v.strip() for r in rows for c, v in r.items() if "Email" in c and v):
        print("NOTE: the CSV has student e-mails in its StudentEmail/CareTeam columns; keep this workbook local (it is not git-tracked).")
    return list(rows[0].keys()), out


def num(v: str):
    try:
        f = float(v)
        return int(f) if f.is_integer() else f
    except (TypeError, ValueError):
        return v


def style_header(ws, ncols: int) -> None:
    for c in range(1, ncols + 1):
        cell = ws.cell(row=1, column=c)
        cell.font = Font(bold=True, color="FFFFFF")
        cell.fill = PatternFill("solid", fgColor=NAVY)
        cell.alignment = Alignment(wrap_text=True, vertical="top")
    ws.row_dimensions[1].height = 45
    ws.freeze_panes = "B2"


def add_table(ws, name: str, ncols: int, nrows: int, calc: dict[int, str] | None = None) -> None:
    t = Table(displayName=name, ref=f"A1:{get_column_letter(ncols)}{nrows + 1}")
    t.tableStyleInfo = TableStyleInfo(name="TableStyleMedium2", showRowStripes=True)
    t._initialise_columns()
    for i, col in enumerate(t.tableColumns, start=1):
        col.name = str(ws.cell(row=1, column=i).value)
    for idx, formula in (calc or {}).items():
        t.tableColumns[idx].calculatedColumnFormula = TableFormula(attr_text=formula)
    ws.add_table(t)


def build_workbook(data: dict, role_cols: list[str], role_rows: list[dict], topics: list[dict], taxonomy: dict,
                   source: str) -> Workbook:
    wb = Workbook()
    sessions = data["sessions"]
    keys = {s["id"]: session_key(s) for s in sessions}
    topic_order = {t["TopicLabel"]: i for i, t in enumerate(topics)}
    tax = lambda role, col: (taxonomy.get(role) or {}).get(col, "").strip()  # noqa: E731

    S = {name: get_column_letter(i + 1) for i, (name, _) in enumerate(SESSION_COLUMNS)}
    R = {name: get_column_letter(i + 1) for i, (name, _) in enumerate(REG_COLUMNS)}
    last_s = len(sessions) + 1
    rng_s = lambda col: f"Sessions!${S[col]}$2:${S[col]}${last_s}"  # noqa: E731
    rng_r = lambda col: f"Registrations!${R[col]}$2:${R[col]}${LEDGER_ROWS + 1}"  # noqa: E731

    # README
    ws = wb.active
    ws.title = "README"
    ws.column_dimensions["A"].width = 150
    for r, (kind, text) in enumerate(readme_lines(source, len(role_rows), len(sessions)), start=1):
        c = ws.cell(row=r, column=1, value=text)
        c.alignment = Alignment(wrap_text=True, vertical="top")
        if kind == "title":
            c.font = Font(bold=True, size=16, color=NAVY)
        elif kind == "h":
            c.font = Font(bold=True, size=12, color="FFFFFF")
            c.fill = PatternFill("solid", fgColor=NAVY)

    # Sessions
    ws = wb.create_sheet("Sessions")
    ws.append([n for n, _ in SESSION_COLUMNS])
    by_id = {s["id"]: s for s in sessions}
    for r, s in enumerate(sessions, start=2):
        roles = [data["roles"][i] for i in s["roles"]]
        prim = sorted({tax(x, "Topic_Primary") for x in roles if tax(x, "Topic_Primary")}, key=lambda t: topic_order.get(t, 99))
        first = by_id.get(s.get("runId"), s)
        desc = (data["desc"].get(s["sc"]) or data["desc"].get(s["grp"]) or {}).get("t", "")
        k = f"{S['SessionKey_text']}{r}"
        vals = {
            "SessionKey_text": keys[s["id"]], "SessionNumber_number": s["id"] + 1, "ScenarioName_text": s["sc"],
            "ClassName_text": s["grp"] or s["sc"], "DayNumber_number": s["day"] or 1, "DaysInClass_number": s.get("days", 1),
            "MultiDayFirstSessionKey_text": keys[first["id"]] if s["grp"] else "",
            "TrainingDate_date": stamp(s["d"], "00:00"), "TrainingDayOfWeek_text": s["dow"],
            "TrainingStartTime_text": s["stx"], "TrainingEndTime_text": s["etx"], "TimeZone_text": s["tz"],
            "TrainingDurationMinutes_number": s["dur"], "LocationBuildingNumber_number": num(s["bnum"]),
            "LocationRoomNumber_number": num(s["rnum"]), "LocationCombined_text": s["loc"],
            "IsVirtual_text": "Yes" if s["virt"] else "No", "VirtualEvent_TeamsLink_url": s.get("tl", ""),
            "TeamsLinkStatus_text": f'=IF({S["IsVirtual_text"]}{r}<>"Yes","Not needed (in person)",'
                                    f'IF({S["VirtualEvent_TeamsLink_url"]}{r}="","Needed","Ready"))',
            "sessionActive_text": "true", "SeatsMax_number": s["cap"], "SeatsHeld_number": 0,
            "SeatsTaken_number": f'=MIN(COUNTIFS({rng_r("SessionKey_text")},{k},{rng_r("RegistrationStatus_text")},"Active"),'
                                 f'MAX(0,{S["SeatsMax_number"]}{r}-{S["SeatsHeld_number"]}{r}))',
            "SeatsAvailable_number": f'=MAX(0,{S["SeatsMax_number"]}{r}-{S["SeatsHeld_number"]}{r}-{S["SeatsTaken_number"]}{r})',
            "SeatsWaitlisted_number": f'=COUNTIFS({rng_r("SessionKey_text")},{k},{rng_r("RegistrationStatus_text")},"Waitlisted")'
                                      f'+MAX(0,COUNTIFS({rng_r("SessionKey_text")},{k},{rng_r("RegistrationStatus_text")},"Active")'
                                      f'-MAX(0,{S["SeatsMax_number"]}{r}-{S["SeatsHeld_number"]}{r}))',
            "SessionStatus_text": f'=IF(OR(LOWER({S["sessionActive_text"]}{r})="false",LOWER({S["sessionActive_text"]}{r})="cancelled"),'
                                  f'"Cancelled",IF({S["SeatsAvailable_number"]}{r}<=0,"Full",'
                                  f'IF({S["SeatsAvailable_number"]}{r}<=3,"Almost full","Open")))',
            "RegisteredStudentEmails_multitext": None,
            "EligibleRoleCount_number": len(roles), "EligibleRoles_multitext": "; ".join(roles),
            "TopicsPrimary_multitext": "; ".join(prim), "ClassDescription_multitext": desc,
        }
        ws.append([vals[n] for n, _ in SESSION_COLUMNS])
        col = S["RegisteredStudentEmails_multitext"]
        # Oldest registrations first; only those inside the seat limit (the ActiveSeatNumber rule).
        ws[f"{col}{r}"] = ArrayFormula(
            f"{col}{r}",
            f'=_xlfn.TEXTJOIN("; ",TRUE,IF(({rng_r("SessionKey_text")}={k})*({rng_r("CapacityCheck_text")}="Confirmed"),'
            f'{rng_r("studentEmail_text")},""))')
        ws[f"{S['TrainingDate_date']}{r}"].number_format = "yyyy-mm-dd"
    style_header(ws, len(SESSION_COLUMNS))
    for i, (_, w) in enumerate(SESSION_COLUMNS, start=1):
        ws.column_dimensions[get_column_letter(i)].width = w
    add_table(ws, "tblSessions", len(SESSION_COLUMNS), len(sessions))
    st = f"{S['SessionStatus_text']}2:{S['SessionStatus_text']}{last_s}"
    ws.conditional_formatting.add(st, FormulaRule(formula=[f'${S["SessionStatus_text"]}2="Full"'], fill=PatternFill("solid", fgColor="F8D7DA")))
    ws.conditional_formatting.add(st, FormulaRule(formula=[f'${S["SessionStatus_text"]}2="Almost full"'], fill=PatternFill("solid", fgColor="FFF3CD")))
    ws.conditional_formatting.add(st, FormulaRule(formula=[f'${S["SessionStatus_text"]}2="Cancelled"'], fill=PatternFill("solid", fgColor="D9D9D9")))
    tl = f"{S['TeamsLinkStatus_text']}2:{S['TeamsLinkStatus_text']}{last_s}"
    ws.conditional_formatting.add(tl, FormulaRule(formula=[f'${S["TeamsLinkStatus_text"]}2="Needed"'], fill=PatternFill("solid", fgColor=GOLD)))
    for name in ("SeatsMax_number", "SeatsHeld_number", "VirtualEvent_TeamsLink_url", "sessionActive_text"):
        ws.cell(row=1, column=list(S).index(name) + 1).fill = PatternFill("solid", fgColor="205493")

    # SessionRoles (the existing User_MasterScheduleList rows)
    ws = wb.create_sheet("SessionRoles")
    cols = role_cols + [c for c in NEW_ROLE_COLUMNS if c not in role_cols]
    ws.append(cols)
    key_col = get_column_letter(cols.index("SessionKey_text") + 1)
    mirror = dict(MIRRORED, SessionStatus_text="SessionStatus_text",
                  RegisteredStudentEmails_multitext="RegisteredStudentEmails_multitext")
    for r, row in enumerate(role_rows, start=2):
        role = row["_role"]
        extra = {
            "SessionKey_text": keys[row["_sid"]], "TopicPrimary_text": tax(role, "Topic_Primary"),
            "TopicsAlsoListed_text": tax(role, "Topics_AlsoListed"), "JobFamily_text": tax(role, "JobFamily"),
            "Specialty_text": tax(role, "Specialty"), "CareSetting_text": tax(role, "CareSetting"),
            "IsMostCommonRole_text": tax(role, "IsMostCommon") or "No", "PickThisIf_text": tax(role, "PickThisIf"),
        }
        out = []
        for c in cols:
            if c in mirror:
                text = "" if c.endswith("_number") else '&""'  # INDEX turns a blank text cell into 0 without &""
                out.append(f'=IFERROR(INDEX({rng_s(mirror[c])},MATCH(${key_col}{r},{rng_s("SessionKey_text")},0)){text},"")')
            elif c in extra:
                out.append(extra[c])
            else:
                v = row.get(c, "")
                out.append(num(v) if c.endswith("_number") and isinstance(v, str) else v)
        ws.append(out)
        if "TrainingDate_date" in cols:
            ws.cell(row=r, column=cols.index("TrainingDate_date") + 1).number_format = "yyyy-mm-dd"
    style_header(ws, len(cols))
    for i, c in enumerate(cols, start=1):
        ws.column_dimensions[get_column_letter(i)].width = 30 if c in ("RoleName_text", "ScenarioName_text", "SessionKey_text") else 16
        if c in NEW_ROLE_COLUMNS:
            ws.cell(row=1, column=i).fill = PatternFill("solid", fgColor="205493")
        if c in mirror:
            ws.cell(row=1, column=i).fill = PatternFill("solid", fgColor="5B616B")
    add_table(ws, "tblSessionRoles", len(cols), len(role_rows))

    # Registrations (seat ledger = Desk Reservations)
    ws = wb.create_sheet("Registrations")
    ws.append([n for n, _ in REG_COLUMNS])
    # Excel stores structured references in their long form ([#This Row]), not the [@col] shorthand.
    me = lambda col: f"tblRegistrations[[#This Row],[{col}]]"  # noqa: E731
    allc = lambda col: f"tblRegistrations[{col}]"  # noqa: E731
    lookup = lambda col: f'INDEX({rng_s(col)},MATCH({me("SessionKey_text")},{rng_s("SessionKey_text")},0))'  # noqa: E731
    seat = (f'IF({me("RegistrationStatus_text")}="Active",COUNTIFS({allc("SessionKey_text")},{me("SessionKey_text")},'
            f'{allc("RegistrationStatus_text")},"Active",{allc("RegistrationId_number")},"<="&{me("RegistrationId_number")}),"")')
    cap = (f'IF({me("ActiveSeatNumber_number")}="","",IF({me("ActiveSeatNumber_number")}<=IFERROR({lookup("SeatsMax_number")}'
           f'-{lookup("SeatsHeld_number")},0),"Confirmed","Over capacity - flow waitlists"))')
    ws.append([1, "", "example.student@va.gov", "Example Student", "", "", "", "Example (delete me)", "", "", "",
               "", ""])
    seat_cell = (f'=IF(H2="Active",COUNTIFS({rng_r("SessionKey_text")},B2,{rng_r("RegistrationStatus_text")},"Active",'
                 f'{rng_r("RegistrationId_number")},"<="&A2),"")')
    cap_cell = (f'=IF(L2="","",IF(L2<=IFERROR(INDEX({rng_s("SeatsMax_number")},MATCH(B2,{rng_s("SessionKey_text")},0))'
                f'-INDEX({rng_s("SeatsHeld_number")},MATCH(B2,{rng_s("SessionKey_text")},0)),0),"Confirmed","Over capacity - flow waitlists"))')
    ws["L2"], ws["M2"] = seat_cell, cap_cell
    style_header(ws, len(REG_COLUMNS))
    for i, (_, w) in enumerate(REG_COLUMNS, start=1):
        ws.column_dimensions[get_column_letter(i)].width = w
    add_table(ws, "tblRegistrations", len(REG_COLUMNS), 1, {11: seat, 12: cap})
    dv_key = DataValidation(type="list", formula1=f"={rng_s('SessionKey_text')}", allow_blank=True)
    dv_status = DataValidation(type="list", formula1='"Active,Waitlisted,Cancelled"', allow_blank=True)
    ws.add_data_validation(dv_key)
    ws.add_data_validation(dv_status)
    dv_key.add(f"B2:B{LEDGER_ROWS + 1}")
    dv_status.add(f"H3:H{LEDGER_ROWS + 1}")

    # Roles, Topics, ColumnGuide
    for title, header, rows in (
        ("Roles", list(next(iter(taxonomy.values())).keys()), list(taxonomy.values())),
        ("Topics", list(topics[0].keys()), topics),
    ):
        ws = wb.create_sheet(title)
        ws.append(header)
        for r in rows:
            ws.append([num(r[h]) if h in ("SortOrder", "SessionCount", "ClassCount") else r[h] for h in header])
        style_header(ws, len(header))
        for i in range(1, len(header) + 1):
            ws.column_dimensions[get_column_letter(i)].width = 28
        add_table(ws, f"tbl{title}", len(header), len(rows))
    ws = wb.create_sheet("ColumnGuide")
    head = ["List", "Column", "SharePoint type", "Status", "Written by", "Notes"]
    ws.append(head)
    for g in COLUMN_GUIDE:
        ws.append(list(g))
    style_header(ws, len(head))
    for col, w in zip("ABCDEF", (30, 44, 30, 10, 26, 90)):
        ws.column_dimensions[col].width = w
    for row in ws.iter_rows(min_row=2):
        for c in row:
            c.alignment = Alignment(wrap_text=True, vertical="top")
    add_table(ws, "tblColumnGuide", len(head), len(COLUMN_GUIDE))
    wb.active = 0
    return wb


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--schedule", help="User_MasterScheduleList CSV export; keeps every column and value as exported.")
    ap.add_argument("--from-html", help="Rebuild the rows from a generated registration page (default: docs\\index.html).")
    ap.add_argument("--topics", help="Role picker areas CSV (default: newest data\\v*_roleTopics.csv).")
    ap.add_argument("--taxonomy", help="Role taxonomy CSV (default: newest data\\v*_roleTaxonomy.csv).")
    ap.add_argument("--out", help="Output .xlsx (default: src\\sharePoint\\list\\users_MasterScheduleList\\v<VERSION>_"
                                  f"{OUT_NAME}; with --schedule, its local\\ subfolder).")
    args = ap.parse_args()

    root = find_repo_root(Path(__file__).resolve().parent)
    version = (root / "VERSION").read_text(encoding="utf-8").strip()
    topics, taxonomy = load_taxonomy_rows(root, args.topics, args.taxonomy)
    if args.schedule:
        schedule = Path(args.schedule)
        data = build_data(schedule, None, None)
        role_cols, role_rows = role_rows_from_csv(schedule, data)
        source = schedule.name
    else:
        page = Path(args.from_html) if args.from_html else root.joinpath(*DEFAULT_OUT.split("\\"))
        data = data_from_html(page)
        role_cols, role_rows = ORIGINAL_COLUMNS, role_rows_from_page(data)
        source = f"{page.name} (schedule {data['meta']['source']}; columns the page does not carry are blank)"
    missing = sorted({r["_role"] for r in role_rows} - set(taxonomy))
    if missing:
        print(f"WARNING: {len(missing)} role(s) have no taxonomy row: {', '.join(missing)}")

    folder = root.joinpath(*OUT_FOLDER.split("\\"))
    out = Path(args.out) if args.out else (folder / "local" if args.schedule else folder) / f"v{version}_{OUT_NAME}"
    out.parent.mkdir(parents=True, exist_ok=True)
    build_workbook(data, role_cols, role_rows, topics, taxonomy, source).save(out)
    print(f"Wrote {out} ({len(role_rows)} role rows, {len(data['sessions'])} sessions)")


if __name__ == "__main__":
    main()

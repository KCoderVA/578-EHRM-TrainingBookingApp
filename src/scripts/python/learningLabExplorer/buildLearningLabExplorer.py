#   Copyright 2026-12-10 Coder, Kyle J. (github.com/KCoderVA)
#
#   Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License. You may obtain a copy of the License at
#
#       http://www.apache.org/licenses/LICENSE-2.0
#
#   Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the License for the specific language governing permissions and limitations under the License.
"""Build the self-contained Learning Lab class-registration page (docs/index.html).

Reads the role-by-session schedule export (User_MasterScheduleList CSV), fills in class
descriptions from the MasterScheduleList export and the national EHRM Scenario list, sorts every
role into the areas of the two-step role picker (data/v*_roleTopics.csv + data/v*_roleTaxonomy.csv),
embeds the page images from assets/images/learningLabExplorer/, and writes a single HTML file with
everything inside it. Rerun it whenever the schedule CSV or the role taxonomy changes.

Usage (from anywhere inside the repo):
    python buildLearningLabExplorer.py
    python buildLearningLabExplorer.py --schedule <csv> --out <html> --copy-to <html>
    python buildLearningLabExplorer.py --from-html docs/index.html      # rebuild from the data already in a page
    python buildLearningLabExplorer.py --update-taxonomy --export-sessions <csv>

Only the Python standard library is required.
"""
from __future__ import annotations

import argparse
import base64
import csv
import json
import re
import sys
from collections import defaultdict
from datetime import datetime
from pathlib import Path

EXPLORER_VERSION = "v9"

DEFAULT_SCHEDULE = r"src\sharePoint\list\users_MasterScheduleList\2026.12.11_User_MasterScheduleList.csv"
DEFAULT_MASTER = r"src\sharePoint\list\masterScheduleList\local\2026.12.08_MasterScheduleList.csv"
DEFAULT_SCENARIOS = r"src\sharePoint\list\nationalEHRM\sandbox\ehrmScenarios\local\Scenario.csv"
DEFAULT_IMAGES = r"assets\images\learningLabExplorer"
DEFAULT_OUT = r"docs\index.html"
DEFAULT_TAXONOMY_DIR = r"src\scripts\python\learningLabExplorer\data"

# Role taxonomy CSV: the first block is edited by hand; the "computed" block is refreshed by --update-taxonomy.
TAXONOMY_FIELDS = ["RoleName_Official", "Topic_Primary", "Topics_AlsoListed", "JobFamily", "Specialty", "CareSetting",
                   "IsMostCommon", "PickThisIf", "SearchKeywords", "ConsolidationGroup", "Recommendation", "NameIssue"]
TAXONOMY_COMPUTED = ["SessionCount", "ClassCount", "Classes", "IdenticalClassListAs"]
TOPIC_FIELDS = ["SortOrder", "TopicLabel", "TopicDescription", "GroupRolesBy", "PickerGuidance_Html"]
FALLBACK_TOPIC = "Research, Infection Prevention & Other"

# Web-sized copies of the official artwork (see src/scripts/README.md for their sources).
IMAGE_FILES = {
    "__IMG_LOGO__": "hinesVaBanner_header.png",
    "__IMG_HERO__": "hinesDashCheetah_hero.jpg",
    "__IMG_TEAM__": "hinesAnalyticsLogo_footer.svg",
    "__IMG_ICON__": "vaSeal_favicon.png",
}
MIME_TYPES = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".svg": "image/svg+xml",
              ".webp": "image/webp", ".gif": "image/gif"}
BLANK_IMAGE = "data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"

DAY_RE = re.compile(r"^(.*?)\s*[-\u2013\u2014]\s*Day\s*(\d+)\s*$", re.I)


def central_tz(day: datetime) -> str:
    """CST or CDT for a date in US Central time (DST runs from the 2nd Sunday of March to the 1st Sunday of November)."""
    march = datetime(day.year, 3, 8)
    nov = datetime(day.year, 11, 1)
    dst_start = march.replace(day=8 + (6 - march.weekday()) % 7)
    dst_end = nov.replace(day=1 + (6 - nov.weekday()) % 7)
    return "CDT" if dst_start <= day.replace(hour=0, minute=0, second=0) < dst_end else "CST"


def find_repo_root(start: Path) -> Path:
    for p in [start, *start.parents]:
        if (p / "VERSION").is_file() and (p / ".git").exists():
            return p
    sys.exit("Could not find the repo root (a folder containing VERSION and .git).")


def norm_key(text: str) -> str:
    return re.sub(r"[^a-z0-9]", "", (text or "").lower())


def clean_text(text: str) -> str:
    text = (text or "").replace("\r\n", "\n").replace("\r", "\n").replace("\u00a0", " ")
    paras = [re.sub(r"[ \t]+", " ", p).strip() for p in re.split(r"\n\s*\n", text)]
    return "\n\n".join(p for p in paras if p)


def read_csv(path: Path, encodings: tuple[str, ...], skip_lines: int = 0) -> list[dict]:
    last_err: Exception | None = None
    for enc in encodings:
        try:
            with path.open(encoding=enc, newline="") as fh:
                for _ in range(skip_lines):
                    fh.readline()
                return list(csv.DictReader(fh))
        except UnicodeDecodeError as err:
            last_err = err
    raise last_err  # type: ignore[misc]


def load_descriptions(schedule_rows, master_path: Path | None, scenario_path: Path | None):
    """Description per scenario: schedule CSV first, then MasterScheduleList, then Scenario.csv workflows."""
    by_name: dict[str, str] = {}
    for r in schedule_rows:
        d = clean_text(r.get("scenarioDescription_multitext", ""))
        if d:
            by_name.setdefault(norm_key(r["ScenarioName_text"]), d)
    if master_path and master_path.is_file():
        for r in read_csv(master_path, ("utf-8-sig", "cp1252")):
            d = clean_text(r.get("scenarioDescription_multitext", ""))
            if d:
                by_name.setdefault(norm_key(r.get("ScenarioName_text", "")), d)
    national: dict[str, dict] = {}
    if scenario_path and scenario_path.is_file():
        # First line of this export is a SharePoint ListSchema header, not the column row.
        for r in read_csv(scenario_path, ("utf-8-sig", "cp1252"), skip_lines=1):
            wf = [re.sub(r"^\s*1VA\s*-\s*", "", w).strip() for w in (r.get("Workflows in Scenario") or "").split(",")]
            national[norm_key(r.get("Title", ""))] = {
                "track": (r.get("Track") or "").strip(),
                "svc": ", ".join(p.strip() for p in (r.get("ServiceLine") or "").split(",") if p.strip()),
                "wf": [w for w in wf if w],
            }
    return by_name, national


def link_multi_day_runs(sessions: list[dict]) -> None:
    """Group the days of each multi-day class ("<class> - Day 1", "- Day 2", ...) into runs.

    Day 1 starts a run. Each later day joins the closest earlier run of the same class that is still
    waiting for that day (within 7 days, preferring the same room). The page only lets people sign up
    for Day 1; adding it puts every day of its run in My Class List. A class repeated on several
    dates without "Day N" in its name is a single-session class offered more than once, not a run.
    """
    by_series = defaultdict(list)
    for s in sessions:
        if s["grp"]:
            by_series[s["grp"]].append(s)
    run_total = 0
    for grp, items in sorted(by_series.items()):
        days = max(x["day"] for x in items)
        runs: list[list[dict]] = []
        for s in sorted(items, key=lambda x: (x["d"], x["st"], x["day"])):
            s["days"] = days
            if s["day"] == 1:
                runs.append([s])
                continue
            when = datetime.strptime(s["d"], "%Y-%m-%d")
            waiting = [run for run in runs
                       if run[-1]["day"] == s["day"] - 1 and run[-1]["d"] < s["d"]
                       and (when - datetime.strptime(run[-1]["d"], "%Y-%m-%d")).days <= 7]
            target = max(waiting, key=lambda run: (run[-1]["loc"] == s["loc"], run[-1]["d"], run[-1]["st"]), default=None)
            if target is None:
                print(f"WARNING: {s['sc']} on {s['d']} has no matching earlier day; it will be listed on its own.")
                runs.append([s])
            else:
                target.append(s)
        for run in runs:
            for s in run:
                s["runId"] = run[0]["id"]
                s["run"] = run[0]["d"]
            if len(run) != days:
                print(f"WARNING: {grp} starting {run[0]['d']} has {len(run)} of {days} days.")
            if len({tuple(x["roles"]) for x in run}) > 1:
                print(f"NOTE: the days of {grp} starting {run[0]['d']} are offered to different roles.")
        run_total += len(runs)
    if by_series:
        print(f"Multi-day classes: {len(by_series)} ({run_total} runs) - {', '.join(sorted(by_series))}")


def build_data(schedule_path: Path, master_path: Path | None, scenario_path: Path | None) -> dict:
    rows = read_csv(schedule_path, ("utf-8-sig", "cp1252"))
    by_name, national = load_descriptions(rows, master_path, scenario_path)

    roles = sorted({r["RoleName_text"].strip() for r in rows}, key=str.lower)
    role_idx = {r: i for i, r in enumerate(roles)}

    groups: dict[tuple, dict] = {}
    for r in rows:
        k = (r["ScenarioName_text"].strip(), r["TrainingStart_text"], r["TrainingEnd_text"], r["LocationCombined_text"].strip())
        g = groups.get(k)
        if g is None:
            start = datetime.strptime(r["TrainingStart_text"].strip(), "%m/%d/%Y %I:%M:%S %p")
            end = datetime.strptime(r["TrainingEnd_text"].strip(), "%m/%d/%Y %I:%M:%S %p")
            bnum = (r["LocationBuildingNumber_number"] or "").strip()
            rnum = (r["LocationRoomNumber_number"] or "").strip()
            # Building/room values match what Explorer v5 sent to the Training App.
            if bnum == "999":
                bn = rn = loc = fl = "Virtual CBOC"
            elif bnum == "888":
                bn = rn = loc = fl = "Virtual"
            else:
                bn, rn = f"Building {bnum}", f"Room {rnum}"
                loc, fl = f"{bn} - {rn}", rnum[:1]
            m = DAY_RE.match(k[0])
            g = groups[k] = {
                "sc": k[0],
                "grp": m.group(1).strip() if m else "",
                "day": int(m.group(2)) if m else 0,
                "d": start.strftime("%Y-%m-%d"),
                "st": start.strftime("%H:%M"),
                "et": end.strftime("%H:%M"),
                "dow": start.strftime("%A"),
                "stx": r["TrainingStartTime_text"].strip(),
                "etx": r["TrainingEndTime_text"].strip(),
                "tz": central_tz(start),
                "dur": int((end - start).total_seconds() // 60),
                "bn": bn, "bnum": bnum, "rn": rn, "rnum": rnum, "fl": fl, "loc": loc,
                "virt": 1 if bnum in ("888", "999") else 0,
                # SharePoint hyperlink exports look like "url, description"; blank until the instructor sends the link.
                "tl": (r.get("VirtualEvent_TeamsLink_url") or "").split(", ")[0].strip() if bnum in ("888", "999") else "",
                "cap": int(float(r["RoomCapacityMax_number"] or 0)),
                "qty": int(float(r["RoleQTY_number"] or 0)),
                "dt": r["TrainingCombinedDateTime_text"].strip(),
                "roles": set(),
            }
        g["roles"].add(role_idx[r["RoleName_text"].strip()])

    sessions = sorted(groups.values(), key=lambda s: (s["d"], s["st"], s["sc"].lower(), s["loc"]))
    for s in sessions:
        if not s["tl"]:
            del s["tl"]
    for i, s in enumerate(sessions):
        s["id"] = i
        s["roles"] = sorted(s["roles"])
        if not s["qty"]:
            s["qty"] = len(s["roles"])

    link_multi_day_runs(sessions)

    desc: dict[str, dict] = {}
    missing = []
    names = sorted({s["sc"] for s in sessions})
    for name in names:
        m = DAY_RE.match(name)
        keys = [norm_key(name)] + ([norm_key(m.group(1))] if m else [])
        entry: dict = {}
        text = next((by_name[k] for k in keys if k in by_name), "")
        if text:
            entry["t"] = text
        else:
            missing.append(name)
        nat = next((national[k] for k in keys if k in national), None)
        if nat:
            entry.update({k: v for k, v in nat.items() if v})
        if entry:
            desc[name] = entry

    dates = sorted({s["d"] for s in sessions})
    stamp = re.match(r"(\d{4})\.(\d{2})\.(\d{2})", schedule_path.name)
    updated = datetime(int(stamp[1]), int(stamp[2]), int(stamp[3])) if stamp else datetime.fromtimestamp(schedule_path.stat().st_mtime)
    meta = {
        "first": dates[0], "last": dates[-1],
        "updated": f"{updated:%B} {updated.day}, {updated.year}",
        "source": schedule_path.name,
        "built": datetime.now().strftime("%Y-%m-%d %H:%M"),
    }
    print(f"Rows: {len(rows)} | sessions: {len(sessions)} | classes: {len(names)} | roles: {len(roles)}")
    print(f"Classes without a description ({len(missing)}): {', '.join(missing) if missing else 'none'}")
    no_info = [n for n in missing if n not in desc]
    print(f"  ...of those, with no workflow list either ({len(no_info)}): {', '.join(no_info) if no_info else 'none'}")
    return {"roles": roles, "sessions": sessions, "desc": desc, "meta": meta}


def newest_versioned(folder: Path, suffix: str) -> Path | None:
    """Newest v<MAJOR>.<MINOR>.<PATCH>_<suffix> file in folder (files are renamed with the release that changed them)."""
    def semver(p: Path) -> tuple[int, ...]:
        m = re.match(r"v(\d+)\.(\d+)\.(\d+)_", p.name)
        return tuple(map(int, m.groups())) if m else (-1,)
    found = sorted(folder.glob(f"v*_{suffix}"), key=semver)
    return found[-1] if found else None


def role_classes(data: dict) -> list[list[str]]:
    """Sorted class names (multi-day classes counted once) offered to each role."""
    out = [set() for _ in data["roles"]]
    for s in data["sessions"]:
        for i in s["roles"]:
            out[i].add(s["grp"] or s["sc"])
    return [sorted(c, key=str.lower) for c in out]


def role_session_counts(data: dict) -> list[int]:
    """Sign-up count per role, matching the page (Day 2+ of a multi-day run is not a separate sign-up)."""
    counts = [0] * len(data["roles"])
    for s in data["sessions"]:
        if s.get("runId") is None or s["runId"] == s["id"]:
            for i in s["roles"]:
                counts[i] += 1
    return counts


def split_list(text: str) -> list[str]:
    return [p.strip() for p in (text or "").split(";") if p.strip()]


def load_taxonomy(topics_path: Path | None, roles_path: Path | None, data: dict) -> tuple[list[dict], list[dict]]:
    """Topics for step 1 of the role picker and the topic/family/specialty of every role, as embedded in the page."""
    if not topics_path or not topics_path.is_file() or not roles_path or not roles_path.is_file():
        print("NOTE: role taxonomy CSVs not found; the role picker shows one list of every role.")
        return [], []
    topic_rows = sorted(read_csv(topics_path, ("utf-8-sig", "cp1252")), key=lambda r: int(r["SortOrder"] or 0))
    topics = [{"l": r["TopicLabel"].strip(), "d": r["TopicDescription"].strip(),
               "g": "f" if r["GroupRolesBy"].strip().lower() == "jobfamily" else "sp",
               "h": r["PickerGuidance_Html"].strip()} for r in topic_rows]
    topic_idx = {t["l"]: i for i, t in enumerate(topics)}
    fallback = topic_idx.get(FALLBACK_TOPIC, len(topics) - 1)
    by_role = {r["RoleName_Official"].strip(): r for r in read_csv(roles_path, ("utf-8-sig", "cp1252"))}
    info, missing = [], []
    for role in data["roles"]:
        r = by_role.get(role)
        if r is None:
            missing.append(role)
            info.append({"t": [fallback], "f": "", "sp": "", "c": 0, "p": "", "k": ""})
            continue
        names = [r["Topic_Primary"].strip()] + split_list(r["Topics_AlsoListed"])
        unknown = [n for n in names if n not in topic_idx]
        if unknown:
            print(f"WARNING: {role}: unknown topic(s) {unknown}; check {roles_path.name} against {topics_path.name}.")
        idx = list(dict.fromkeys(topic_idx[n] for n in names if n in topic_idx)) or [fallback]
        info.append({"t": idx, "f": r["JobFamily"].strip(), "sp": r["Specialty"].strip(),
                     "c": 1 if r["IsMostCommon"].strip().lower() in ("yes", "y", "true", "1") else 0,
                     "p": r["PickThisIf"].strip(), "k": r["SearchKeywords"].strip()})
    if missing:
        print(f"WARNING: {len(missing)} role(s) are not in {roles_path.name} and are listed under '{topics[fallback]['l']}': "
              f"{', '.join(missing)}. Run with --update-taxonomy, then fill in their rows.")
    return topics, info


def update_taxonomy(roles_path: Path, data: dict) -> None:
    """Refresh the computed columns, add rows for new roles, and flag roles that are no longer scheduled."""
    rows = {r["RoleName_Official"].strip(): r for r in read_csv(roles_path, ("utf-8-sig", "cp1252"))} if roles_path.is_file() else {}
    classes, counts = role_classes(data), role_session_counts(data)
    sig = defaultdict(list)
    for i, role in enumerate(data["roles"]):
        sig[tuple(classes[i])].append(role)
    out = []
    for i, role in enumerate(data["roles"]):
        r = {k: (rows.get(role) or {}).get(k, "") for k in TAXONOMY_FIELDS}
        r["RoleName_Official"] = role
        r.update({"SessionCount": counts[i], "ClassCount": len(classes[i]), "Classes": "; ".join(classes[i]),
                  "IdenticalClassListAs": "; ".join(x for x in sig[tuple(classes[i])] if x != role)})
        if role not in rows:
            print(f"NEW ROLE: {role} - fill in its Topic_Primary and other columns.")
        out.append(r)
    for role, r in rows.items():
        if role not in set(data["roles"]):
            print(f"NOT SCHEDULED: {role} - kept with SessionCount 0.")
            out.append({**{k: r.get(k, "") for k in TAXONOMY_FIELDS}, "SessionCount": 0, "ClassCount": 0, "Classes": "", "IdenticalClassListAs": ""})
    write_csv(roles_path, TAXONOMY_FIELDS + TAXONOMY_COMPUTED, out)


def export_sessions(path: Path, data: dict, topics: list[dict], info: list[dict]) -> None:
    """One row per role per session (the data embedded in the page) plus the taxonomy columns."""
    rows = []
    for s in data["sessions"]:
        for i in s["roles"]:
            t = info[i] if info else {}
            rows.append({
                "RoleName_Official": data["roles"][i],
                "Topic_Primary": topics[t["t"][0]]["l"] if t else "",
                "Topics_AlsoListed": "; ".join(topics[x]["l"] for x in t["t"][1:]) if t else "",
                "JobFamily": t.get("f", ""), "Specialty": t.get("sp", ""), "IsMostCommon": "Yes" if t.get("c") else "",
                "ScenarioName": s["sc"], "ClassName": s["grp"] or s["sc"], "Day": s["day"] or "", "Days": s.get("days", ""),
                "Date": s["d"], "DayOfWeek": s["dow"], "StartTime": s["stx"], "EndTime": s["etx"], "TimeZone": s["tz"],
                "DurationMinutes": s["dur"], "Building": s["bnum"], "Room": s["rnum"], "Location": s["loc"],
                "Virtual": "Yes" if s["virt"] else "", "TeamsLink": s.get("tl", ""), "RoomCapacity": s["cap"],
                "RoleQty": s["qty"], "TrainingCombinedDateTime": s["dt"], "SessionId": s["id"],
                "MultiDayRunId": "" if s.get("runId") is None else s["runId"],
            })
    write_csv(path, list(rows[0].keys()) if rows else ["RoleName_Official"], rows)


def write_csv(path: Path, fields: list[str], rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8-sig", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)
    print(f"Wrote {path} ({len(rows)} rows)")


def data_from_html(path: Path) -> dict:
    """The data a previously generated page embedded, so the page can be rebuilt without the local CSV exports."""
    html = path.read_text(encoding="utf-8")
    start = html.find("const DATA = ")
    if start < 0:
        sys.exit(f"No embedded data found in {path}.")
    data, _ = json.JSONDecoder().raw_decode(html, start + len("const DATA = "))
    data.pop("topics", None)
    data.pop("rt", None)
    data["meta"]["built"] = datetime.now().strftime("%Y-%m-%d %H:%M")
    print(f"Loaded {path.name}: {len(data['sessions'])} sessions | {len(data['roles'])} roles | source {data['meta']['source']}")
    return data


def load_images(folder: Path) -> dict[str, str]:
    """Return a data: URI per image placeholder so the page needs no other files."""
    images: dict[str, str] = {}
    for token, name in IMAGE_FILES.items():
        path = folder / name
        if path.is_file():
            mime = MIME_TYPES.get(path.suffix.lower(), "application/octet-stream")
            images[token] = f"data:{mime};base64,{base64.b64encode(path.read_bytes()).decode('ascii')}"
        else:
            print(f"NOTE: image not found ({path}); the page shows a blank space instead.")
            images[token] = BLANK_IMAGE
    return images


def render_html(data: dict, images: dict[str, str]) -> str:
    payload = json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")
    html = HTML_TEMPLATE
    for token, uri in images.items():
        html = html.replace(token, uri)
    return (html
            .replace("__EXPLORER_VERSION__", EXPLORER_VERSION)
            .replace("__BUILT__", data["meta"]["built"])
            .replace("__SOURCE__", data["meta"]["source"])
            .replace("__DATA_JSON__", payload))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--schedule", help="User_MasterScheduleList CSV export (one row per role per session).")
    ap.add_argument("--master", help="MasterScheduleList CSV export used as a description fallback.")
    ap.add_argument("--scenarios", help="National EHRM Scenario.csv used for workflow lists.")
    ap.add_argument("--images", help="Folder with the page images (default: assets\\images\\learningLabExplorer).")
    ap.add_argument("--out", help="Output HTML path (default: docs\\index.html).")
    ap.add_argument("--copy-to", action="append", default=[], help="Extra path(s) to write the same HTML to.")
    ap.add_argument("--from-html", help="Rebuild from the data embedded in an earlier generated page instead of the CSV exports.")
    ap.add_argument("--topics", help="Role picker areas CSV (default: newest data\\v*_roleTopics.csv).")
    ap.add_argument("--taxonomy", help="Role taxonomy CSV (default: newest data\\v*_roleTaxonomy.csv).")
    ap.add_argument("--update-taxonomy", action="store_true",
                    help="Refresh the taxonomy CSV's computed columns and add rows for new roles before building.")
    ap.add_argument("--export-sessions", help="Also write one CSV row per role per session, with the taxonomy columns.")
    args = ap.parse_args()

    root = find_repo_root(Path(__file__).resolve().parent)

    def resolve(value: str | None, default: str) -> Path:
        return Path(value) if value else root.joinpath(*default.split("\\"))

    if args.from_html:
        data = data_from_html(Path(args.from_html))
    else:
        schedule = resolve(args.schedule, DEFAULT_SCHEDULE)
        if not schedule.is_file():
            sys.exit(f"Schedule CSV not found: {schedule}")
        master, scenarios = resolve(args.master, DEFAULT_MASTER), resolve(args.scenarios, DEFAULT_SCENARIOS)
        for label, p in (("MasterScheduleList", master), ("Scenario", scenarios)):
            if not p.is_file():
                print(f"NOTE: {label} CSV not found ({p}); skipping that description source.")
        data = build_data(schedule, master, scenarios)

    tax_dir = resolve(None, DEFAULT_TAXONOMY_DIR)
    topics_path = Path(args.topics) if args.topics else newest_versioned(tax_dir, "roleTopics.csv")
    roles_path = Path(args.taxonomy) if args.taxonomy else newest_versioned(tax_dir, "roleTaxonomy.csv")
    if args.update_taxonomy:
        if not roles_path:
            sys.exit(f"No role taxonomy CSV found in {tax_dir}; pass --taxonomy <new csv path>.")
        update_taxonomy(roles_path, data)
    data["topics"], data["rt"] = load_taxonomy(topics_path, roles_path, data)
    if args.export_sessions:
        export_sessions(Path(args.export_sessions), data, data["topics"], data["rt"])

    html = render_html(data, load_images(resolve(args.images, DEFAULT_IMAGES)))
    for out in [resolve(args.out, DEFAULT_OUT), *map(Path, args.copy_to)]:
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(html, encoding="utf-8", newline="\n")
        print(f"Wrote {out} ({len(html.encode('utf-8')):,} bytes)")


HTML_TEMPLATE = r"""<!DOCTYPE html>
<!--
   Copyright 2026-12-10 Coder, Kyle J. (github.com/KCoderVA)

   Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License. You may obtain a copy of the License at

       http://www.apache.org/licenses/LICENSE-2.0

   Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the License for the specific language governing permissions and limitations under the License.

   GENERATED FILE - do not edit by hand. Rebuild with:
     src/scripts/python/learningLabExplorer/buildLearningLabExplorer.py
   Explorer __EXPLORER_VERSION__ | built __BUILT__ | source __SOURCE__
-->
<html lang="en">

<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta http-equiv="Cache-Control" content="no-cache, no-store, must-revalidate">
  <meta http-equiv="Pragma" content="no-cache">
  <meta http-equiv="Expires" content="0">
  <title>Learning Lab Class Registration | Edward Hines Jr. VA Hospital</title>
  <link rel="icon" type="image/png"
    href="__IMG_ICON__">
  <style>
    :root {
      --navy: #112e51;
      --night: #000b26;
      --night-2: #071a42;
      --blue: #0071bb;
      --blue-d: #205493;
      --blue-l: #e7f2fa;
      --gold: #fdb81e;
      --bg: #f1f3f6;
      --card: #fff;
      --ink: #1b1b1b;
      --muted: #5b616b;
      --line: #d6dbe1;
      --ok: #2e8540;
      --ok-l: #e7f4e4;
      --warn: #8a4b00;
      --warn-l: #fff4e0;
      --danger: #b50909;
      --focus: #fdb81e;
      --multi: #5c3c92;
      --radius: 10px;
      --shadow: 0 1px 3px rgba(17, 46, 81, .12);
      --appbar-h: 64px;
    }

    * {
      box-sizing: border-box
    }

    [hidden] {
      display: none !important
    }

    html {
      scroll-padding-top: calc(var(--appbar-h) + 12px)
    }

    body {
      margin: 0;
      font-family: "Segoe UI", system-ui, -apple-system, Roboto, Arial, sans-serif;
      background: var(--bg);
      color: var(--ink);
      line-height: 1.45;
      font-size: 16px
    }

    button,
    input,
    select,
    a {
      font: inherit
    }

    img {
      max-width: 100%
    }

    :focus-visible {
      outline: 3px solid var(--focus);
      outline-offset: 2px
    }

    .sr-only {
      position: absolute;
      width: 1px;
      height: 1px;
      overflow: hidden;
      clip: rect(0 0 0 0);
      white-space: nowrap
    }

    .skip {
      position: absolute;
      left: -999px;
      top: 8px;
      background: #fff;
      color: var(--navy);
      padding: 8px 12px;
      z-index: 30;
      border-radius: 6px
    }

    .skip:focus {
      left: 8px
    }

    .page {
      container: page/inline-size;
      min-height: 100vh;
      background: var(--bg)
    }

    .wrap {
      padding-left: 24px;
      padding-right: 24px
    }

    .muted {
      color: var(--muted)
    }

    /* phone-sized view (toggle in the app bar) */
    body.phone {
      background: #c5ced9
    }

    body.phone .page {
      max-width: 430px;
      margin: 0 auto;
      box-shadow: 0 0 0 1px #98a4b3, 0 14px 44px rgba(0, 0, 0, .3)
    }

    body.phone dialog {
      width: min(420px, calc(100vw - 24px))
    }

    /* top bar: VA letterhead + the three main actions (stays pinned while scrolling) */
    .va-logo {
      display: block;
      height: 46px;
      width: auto
    }

    .appbar {
      background: #fff;
      color: var(--ink);
      position: sticky;
      top: 0;
      z-index: 6;
      border-bottom: 1px solid var(--line)
    }

    .appbar.scrolled {
      box-shadow: 0 3px 12px rgba(17, 46, 81, .18)
    }

    .appbar-in {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 8px 16px;
      flex-wrap: wrap;
      padding-top: 8px;
      padding-bottom: 8px
    }

    .appbar-logo {
      flex: none
    }

    .appbar-actions {
      display: flex;
      gap: 8px;
      flex-wrap: wrap;
      align-items: center;
      margin-left: auto
    }

    .role-chip {
      max-width: 360px;
      overflow: hidden;
      text-overflow: ellipsis;
      white-space: nowrap;
      display: inline-block
    }

    .ico {
      flex: none
    }

    body.phone .ico-phone,
    body:not(.phone) .ico-desk {
      display: none
    }

    /* buttons */
    .btn {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      gap: 6px;
      border: 1px solid var(--line);
      border-radius: 8px;
      padding: 9px 16px;
      cursor: pointer;
      font-weight: 600;
      background: var(--night-2);
      color: var(--blue-l);
      text-decoration: none;
      line-height: 1.2
    }

    .btn:hover {
      background: var(--blue-l);
      color: var(--night)
    }

    .btn:disabled {
      opacity: .55;
      cursor: not-allowed
    }

    .btn-primary {
      background: var(--blue);
      border-color: var(--blue);
      color: #fff
    }

    .btn-primary:hover {
      background: var(--blue-d)
    }

    .btn-on-dark {
      background: transparent;
      color: #fff;
      border-color: rgba(255, 255, 255, .55)
    }

    .btn-on-dark:hover {
      background: rgba(255, 255, 255, .12)
    }

    .btn-active {
      background: var(--gold);
      border-color: var(--gold);
      color: var(--night)
    }

    .btn-active:hover {
      background: #ffd25e
    }

    .btn-remove {
      color: var(--danger);
      border-color: #e7b4b4
    }

    .btn-remove:hover {
      background: #fbeaea
    }

    .link {
      background: none;
      border: 0;
      padding: 0;
      color: var(--blue-d);
      text-decoration: underline;
      cursor: pointer;
      font-weight: 600
    }

    .count {
      display: inline-block;
      min-width: 1.7em;
      padding: 1px 7px;
      border-radius: 999px;
      background: var(--focus);
      color: #000;
      font-size: .8rem;
      text-align: center;
      font-weight: 700
    }

    /* hero */
    .hero {
      background: linear-gradient(100deg, var(--night-2) 0%, var(--night) 55%);
      color: #fff;
      border-bottom: 4px solid var(--gold);
      overflow: hidden
    }

    .hero-in {
      display: grid;
      grid-template-columns: minmax(0, 1fr) auto;
      gap: 8px 32px;
      align-items: end;
      padding-top: 20px
    }

    .hero-text {
      padding-bottom: 22px;
      min-width: 0
    }

    .eyebrow {
      margin: 0;
      color: var(--gold);
      font-weight: 700;
      letter-spacing: .14em;
      text-transform: uppercase;
      font-size: .78rem
    }

    .hero h1 {
      margin: 4px 0 2px;
      font-size: clamp(1.55rem, 2.5cqi, 2.4rem);
      line-height: 1.15
    }

    .hero-sub {
      margin: 0 0 16px;
      color: #c9d4e3;
      font-size: .95rem
    }

    .steps {
      display: flex;
      flex-wrap: wrap;
      gap: 8px 10px;
      margin: 0 0 18px;
      padding: 0;
      list-style: none;
      counter-reset: step;
      font-size: .88rem;
      color: #e3eaf3
    }

    .steps li {
      display: inline-flex;
      align-items: center;
      padding: 5px 12px 5px 6px;
      border: 1px solid rgba(255, 255, 255, .18);
      border-radius: 999px;
      background: rgba(255, 255, 255, .05)
    }

    .steps li::before {
      content: counter(step);
      counter-increment: step;
      display: inline-grid;
      place-items: center;
      width: 1.5em;
      height: 1.5em;
      margin-right: 8px;
      border-radius: 50%;
      background: var(--gold);
      color: var(--night);
      font-size: .76rem;
      font-weight: 800
    }

    .steps strong {
      margin: 0 .25em;
      color: var(--gold)
    }

    /* the art is shown 15% wider than its source (345x240) for better proportions */
    .hero-art {
      display: block;
      height: 240px;
      width: auto;
      aspect-ratio: 397/240
    }

    /* quick filters */
    main {
      padding-bottom: 36px
    }

    .filters {
      margin-top: 14px;
      background: var(--card);
      border: 1px solid var(--line);
      border-radius: var(--radius);
      box-shadow: var(--shadow);
      padding: 8px 10px;
      display: flex;
      flex-wrap: wrap;
      gap: 8px 10px;
      align-items: flex-end;
      width: fit-content;
      max-width: 100%
    }

    .field label {
      display: block;
      font-size: .7rem;
      font-weight: 700;
      color: var(--muted);
      text-transform: uppercase;
      letter-spacing: .4px;
      margin-bottom: 2px
    }

    .field input,
    .field select {
      width: 100%;
      padding: 4px 8px;
      border: 1px solid #aeb5bf;
      border-radius: 7px;
      background: #fff;
      color: var(--ink);
      height: 34px;
      font-size: .9rem
    }

    .field-sort {
      width: 170px
    }

    .field-class {
      width: 290px;
      max-width: 100%
    }

    .more-btn {
      height: 34px;
      padding: 4px 12px;
      font-size: .9rem;
      white-space: nowrap
    }

    .more-btn[aria-expanded="true"] {
      background: var(--blue-l);
      border-color: #9cbfdc
    }

    .active-filters {
      display: flex;
      flex-wrap: wrap;
      gap: 6px;
      align-items: center;
      margin: 10px 2px 0
    }

    .active-filters[hidden] {
      display: none
    }

    .af-label {
      font-size: .78rem;
      font-weight: 700;
      color: var(--muted);
      text-transform: uppercase;
      letter-spacing: .4px;
      margin-right: 2px
    }

    .af-chip {
      border: 1px solid #9cbfdc;
      background: var(--blue-l);
      color: var(--blue-d);
      border-radius: 999px;
      padding: 3px 10px;
      font-size: .85rem;
      cursor: pointer;
      font-weight: 600
    }

    .af-chip:hover {
      background: #d4e8f7
    }

    /* layout: results + collapsible filter panel */
    .layout {
      display: grid;
      grid-template-columns: minmax(0, 1fr);
      gap: 20px;
      align-items: start
    }

    .layout.with-panel {
      grid-template-columns: minmax(0, 1fr) 290px
    }

    .result-bar {
      display: flex;
      justify-content: space-between;
      align-items: center;
      gap: 10px;
      margin: 14px 2px 2px;
      color: var(--muted);
      font-size: .92rem;
      flex-wrap: wrap
    }

    .result-bar strong {
      color: var(--ink)
    }

    .result-note {
      color: var(--muted);
      font-size: .85rem;
      margin: 18px 2px 0
    }

    /* week board (date sort): one row per week, one column per weekday */
    .results-col {
      container: results/inline-size;
      min-width: 0
    }

    .week {
      margin-top: 14px
    }

    .week-head {
      font-size: .78rem;
      text-transform: uppercase;
      letter-spacing: .08em;
      color: var(--muted);
      margin: 0 2px 6px;
      font-weight: 700
    }

    .week-grid {
      display: grid;
      grid-template-columns: repeat(var(--cols), minmax(0, 1fr));
      gap: 8px
    }

    .day {
      background: #e6ebf1;
      border-radius: 10px;
      padding: 6px 6px 8px;
      min-width: 0;
      display: flex;
      flex-direction: column;
      gap: 6px
    }

    .day.none {
      background: #edf0f4
    }

    .day-head {
      margin: 0;
      padding: 3px 6px 1px;
      font-size: .92rem;
      color: var(--navy);
      display: flex;
      justify-content: space-between;
      align-items: baseline;
      gap: 6px;
      flex-wrap: wrap
    }

    .day-head small {
      font-weight: 400;
      color: var(--muted);
      font-size: .78rem
    }

    .d-long {
      display: none
    }

    .day-empty {
      margin: 0;
      padding: 6px;
      color: #8a919b;
      font-size: .85rem;
      font-style: italic
    }

    .day-list {
      display: grid;
      gap: 6px
    }

    .day .sess {
      padding: 9px 11px 10px;
      box-shadow: none
    }

    .list {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(310px, 1fr));
      gap: 10px;
      margin-top: 14px
    }

    /* session cards */
    .sess {
      display: flex;
      flex-direction: column;
      gap: 3px;
      width: 100%;
      text-align: left;
      background: var(--card);
      border: 1px solid var(--line);
      border-left: 5px solid var(--blue);
      border-radius: var(--radius);
      padding: 11px 14px 12px;
      cursor: pointer;
      color: inherit;
      box-shadow: var(--shadow);
      transition: border-color .15s, box-shadow .15s, transform .15s
    }

    .sess>span {
      display: block
    }

    .sess>.sess-when,
    .sess>.sess-tags {
      display: flex
    }

    .sess:hover {
      border-color: #9cbfdc;
      border-left-color: var(--blue-d);
      box-shadow: 0 4px 14px rgba(17, 46, 81, .14);
      transform: translateY(-1px)
    }

    .sess.multi {
      border-left-color: var(--multi)
    }

    .sess.added {
      border-left-color: var(--ok);
      background: #fbfefb
    }

    .sess.cont {
      background: #f6f8fa;
      border-style: dashed;
      border-left-style: solid;
      border-left-color: #9aa5b1;
      box-shadow: none
    }

    .sess.cont.added {
      border-left-color: var(--ok)
    }

    .sess-when {
      justify-content: space-between;
      align-items: baseline;
      gap: 2px 8px;
      flex-wrap: wrap
    }

    .sess-time {
      font-weight: 700;
      color: var(--navy);
      font-size: .93rem
    }

    abbr.tz {
      text-decoration: none;
      font-size: .78em;
      font-weight: 600;
      color: var(--muted);
      letter-spacing: .02em
    }

    .sess-len {
      color: var(--muted);
      font-size: .82rem;
      white-space: nowrap
    }

    .sess-name {
      font-weight: 700;
      font-size: 1.02rem;
      line-height: 1.3
    }

    .sess-meta {
      color: var(--muted);
      font-size: .88rem
    }

    .sess-days {
      font-size: .85rem;
      color: #3d2a63;
      background: #f1ecf8;
      border-radius: 6px;
      padding: 4px 8px;
      margin-top: 3px
    }

    .sess.cont .sess-days {
      background: none;
      padding: 0;
      color: var(--muted)
    }

    .sess-tags {
      flex-wrap: wrap;
      gap: 5px;
      margin-top: 5px
    }

    .pill {
      display: inline-block;
      padding: 2px 9px;
      border-radius: 999px;
      font-size: .76rem;
      font-weight: 700;
      white-space: nowrap
    }

    .pill-ok {
      background: var(--ok-l);
      color: var(--ok)
    }

    .pill-multi {
      background: #ece4f8;
      color: var(--multi)
    }

    .pill-virtual {
      background: var(--blue-l);
      color: var(--blue-d)
    }

    .pill-warn {
      background: var(--warn-l);
      color: var(--warn)
    }

    .pill-roles {
      background: #eceef1;
      color: #3d4551
    }

    .empty {
      background: var(--card);
      border: 1px dashed #aeb5bf;
      border-radius: var(--radius);
      padding: 28px;
      text-align: center;
      color: var(--muted);
      margin-top: 14px
    }

    /* filter panel */
    .panel {
      background: var(--card);
      border: 1px solid var(--line);
      border-radius: var(--radius);
      box-shadow: var(--shadow);
      position: sticky;
      top: calc(var(--appbar-h) + 12px);
      max-height: calc(100vh - var(--appbar-h) - 24px);
      overflow: auto;
      margin-top: 14px
    }

    .panel[hidden] {
      display: none
    }

    .panel {
      font-size: .92rem
    }

    .panel-head {
      display: flex;
      justify-content: space-between;
      align-items: center;
      gap: 10px;
      padding: 9px 12px;
      border-bottom: 1px solid var(--line);
      position: sticky;
      top: 0;
      background: #fff;
      z-index: 1
    }

    .panel-head h2 {
      margin: 0;
      font-size: 1.02rem;
      color: var(--navy)
    }

    .panel-head div {
      display: flex;
      align-items: center;
      gap: 10px
    }

    .psec {
      padding: 9px 12px;
      border-bottom: 1px solid var(--line)
    }

    .psec select {
      width: 100%;
      padding: 4px 8px;
      border: 1px solid #aeb5bf;
      border-radius: 7px;
      height: 32px;
      background: #fff
    }

    .psec:last-child {
      border-bottom: 0
    }

    .psec h3 {
      margin: 0 0 8px;
      font-size: .78rem;
      text-transform: uppercase;
      letter-spacing: .06em;
      color: var(--muted);
      display: flex;
      justify-content: space-between;
      align-items: center;
      gap: 8px
    }

    .psec h3 .link,
    .psec h3 small {
      font-size: .8rem;
      text-transform: none;
      letter-spacing: 0
    }

    .hint {
      font-size: .8rem;
      color: var(--muted);
      margin: 8px 0 0
    }

    .cal {
      display: grid;
      grid-template-columns: 54px repeat(var(--cols), minmax(0, 1fr));
      gap: 4px;
      align-items: center
    }

    .cal-dow,
    .cal-week {
      border: 1px solid transparent;
      background: none;
      font-size: .74rem;
      font-weight: 700;
      border-radius: 6px;
      cursor: pointer;
      padding: 3px 2px
    }

    .cal-dow {
      color: var(--muted);
      text-transform: uppercase;
      text-align: center
    }

    .cal-week {
      color: var(--blue-d);
      text-align: left;
      padding-left: 4px;
      white-space: nowrap
    }

    .cal-dow:hover,
    .cal-week:hover:not(:disabled) {
      background: var(--blue-l)
    }

    .cal-dow[aria-pressed="true"],
    .cal-week[aria-pressed="true"] {
      background: var(--navy);
      color: #fff
    }

    .cal-week:disabled {
      color: #b6bcc5;
      cursor: default
    }

    .cal-day {
      aspect-ratio: 1/1;
      border: 1px solid var(--line);
      border-radius: 8px;
      background: #fff;
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      font-size: .88rem;
      padding: 0;
      cursor: pointer;
      color: var(--ink);
      line-height: 1.05
    }

    .cal-day b {
      font-weight: 700
    }

    .cal-day small {
      font-size: .66rem;
      color: var(--muted);
      min-height: .85em
    }

    .cal-day.lv1 {
      background: #eaf3fc
    }

    .cal-day.lv2 {
      background: #cfe3f6
    }

    .cal-day.lv3 {
      background: #a9cdef
    }

    .cal-day:hover:not(:disabled) {
      border-color: var(--blue)
    }

    .cal-day.sel {
      background: var(--navy);
      border-color: var(--navy);
      color: #fff
    }

    .cal-day.sel small {
      color: #dbe4f0
    }

    .cal-day:disabled {
      opacity: .45;
      cursor: default
    }

    .cal-day.off {
      border-color: transparent;
      background: none;
      color: #b6bcc5;
      cursor: default
    }

    .chips {
      display: flex;
      flex-wrap: wrap;
      gap: 6px
    }

    .chip {
      border: 1px solid var(--line);
      background: #fff;
      border-radius: 999px;
      padding: 4px 11px;
      font-size: .86rem;
      cursor: pointer;
      color: var(--ink)
    }

    .chip small {
      color: var(--muted);
      margin-left: 5px
    }

    .chip:hover:not(:disabled) {
      border-color: var(--blue);
      background: var(--blue-l)
    }

    .chip[aria-pressed="true"] {
      background: var(--navy);
      border-color: var(--navy);
      color: #fff
    }

    .chip[aria-pressed="true"] small {
      color: #dbe4f0
    }

    .chip:disabled {
      opacity: .5;
      cursor: default
    }

    .class-search {
      width: 100%;
      padding: 7px 10px;
      border: 1px solid #aeb5bf;
      border-radius: 7px;
      margin-bottom: 8px
    }

    .checklist {
      max-height: 250px;
      overflow: auto;
      border: 1px solid var(--line);
      border-radius: 8px
    }

    .check {
      display: flex;
      gap: 8px;
      align-items: flex-start;
      padding: 6px 10px;
      border-bottom: 1px solid #eef0f3;
      font-size: .9rem;
      cursor: pointer
    }

    .check:last-child {
      border-bottom: 0
    }

    .check:hover {
      background: var(--blue-l)
    }

    .check input {
      margin-top: 3px;
      accent-color: var(--navy);
      flex: none
    }

    .check small {
      margin-left: auto;
      color: var(--muted);
      padding-left: 6px
    }

    .check.zero {
      color: #8a919b
    }

    .opts .check {
      border: 0;
      padding: 5px 0
    }

    .opts .check:hover {
      background: none
    }

    /* dialogs */
    dialog {
      border: 0;
      padding: 0;
      border-radius: 14px;
      width: min(700px, calc(100vw - 24px));
      max-height: calc(100vh - 24px);
      box-shadow: 0 18px 50px rgba(0, 0, 0, .35);
      color: var(--ink)
    }

    dialog::backdrop {
      background: rgba(0, 11, 38, .6)
    }

    .dlg {
      container: dlg/inline-size;
      display: flex;
      flex-direction: column;
      max-height: calc(100vh - 24px)
    }

    .dlg-head {
      padding: 18px 22px 12px;
      border-bottom: 1px solid var(--line);
      display: flex;
      gap: 12px;
      align-items: flex-start;
      border-top: 5px solid var(--gold);
      border-radius: 14px 14px 0 0
    }

    .dlg-head>div {
      flex: 1;
      min-width: 0
    }

    .dlg-head h2 {
      margin: 0;
      font-size: 1.25rem;
      color: var(--navy)
    }

    .dlg-head p {
      margin: 4px 0 0;
      color: var(--muted);
      font-size: .92rem
    }

    .x {
      border: 0;
      background: none;
      font-size: 1.6rem;
      line-height: 1;
      cursor: pointer;
      color: var(--muted);
      padding: 2px 6px;
      border-radius: 6px
    }

    .x:hover {
      background: var(--bg)
    }

    .dlg-body {
      padding: 16px 22px;
      overflow: auto
    }

    .dlg-foot {
      padding: 12px 22px;
      border-top: 1px solid var(--line);
      display: flex;
      gap: 10px;
      justify-content: flex-end;
      align-items: center;
      flex-wrap: wrap;
      background: #fafbfc;
      border-radius: 0 0 14px 14px
    }

    .dlg-foot .note {
      margin-right: auto;
      color: var(--muted);
      font-size: .88rem
    }

    .dlg-foot[hidden],
    .dlg-body[hidden] {
      display: none
    }

    /* role picker */
    .role-search {
      width: 100%;
      padding: 10px 12px;
      border: 1px solid #aeb5bf;
      border-radius: 8px;
      margin-bottom: 10px
    }

    .role-list {
      display: grid;
      gap: 6px;
      max-height: min(48vh, 440px);
      overflow: auto;
      padding: 2px
    }

    .role-btn {
      display: flex;
      justify-content: space-between;
      gap: 10px;
      width: 100%;
      text-align: left;
      padding: 10px 12px;
      border: 1px solid var(--line);
      border-radius: 8px;
      background: #fff;
      cursor: pointer;
      color: inherit
    }

    .role-btn:hover {
      background: var(--blue-l);
      border-color: #9cbfdc
    }

    .role-btn[aria-current="true"] {
      border-color: var(--blue);
      background: var(--blue-l);
      font-weight: 700
    }

    .role-btn small {
      color: var(--muted);
      white-space: nowrap
    }

    /* two-step role picker: step 1 = area tiles, step 2 = grouped roles */
    .role-step {
      display: inline-block;
      font-size: .78rem;
      font-weight: 700;
      letter-spacing: .04em;
      text-transform: uppercase;
      color: var(--blue-d);
      margin-bottom: 2px
    }

    .topic-grid {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(220px, 1fr));
      gap: 8px;
      padding: 2px
    }

    .topic-btn {
      display: flex;
      flex-direction: column;
      gap: 4px;
      text-align: left;
      padding: 12px;
      border: 1px solid var(--line);
      border-left: 4px solid var(--blue);
      border-radius: 8px;
      background: var(--card, #fff);
      color: inherit;
      cursor: pointer
    }

    .topic-btn:hover,
    .topic-btn:focus-visible {
      background: var(--blue-l);
      border-color: #9cbfdc;
      border-left-color: var(--blue)
    }

    .topic-btn strong {
      font-size: 1rem
    }

    .topic-btn span {
      color: var(--muted);
      font-size: .85rem
    }

    .topic-btn small {
      color: var(--blue-d);
      font-weight: 700
    }

    .topic-btn[aria-current="true"] {
      background: var(--blue-l)
    }

    .role-back {
      margin-bottom: 8px
    }

    .topic-title {
      margin: 0 0 8px;
      font-size: 1.15rem
    }

    .role-groups {
      display: grid;
      gap: 14px
    }

    .role-group h4 {
      margin: 0 0 6px;
      font-size: .82rem;
      letter-spacing: .04em;
      text-transform: uppercase;
      color: var(--muted)
    }

    .role-group .role-list {
      max-height: none;
      overflow: visible
    }

    .role-btn .role-main {
      display: flex;
      flex-direction: column;
      gap: 2px;
      min-width: 0
    }

    .role-btn .role-why {
      font-weight: 400;
      color: var(--muted);
      font-size: .85rem
    }

    .role-btn .role-same {
      font-weight: 400;
      color: var(--blue-d);
      font-size: .8rem
    }

    .role-badge {
      display: inline-block;
      margin-left: 6px;
      padding: 0 6px;
      border-radius: 10px;
      background: var(--gold);
      color: #1b1b1b;
      font-size: .72rem;
      font-weight: 700;
      vertical-align: middle
    }

    .role-hits-head {
      margin: 2px 0 6px;
      color: var(--muted);
      font-size: .85rem
    }

    .role-hits {
      margin-bottom: 12px
    }

    .continue {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      flex-wrap: wrap;
      background: var(--blue-l);
      border: 1px solid #9cbfdc;
      border-radius: 8px;
      padding: 10px 12px;
      margin-bottom: 12px
    }

    .continue[hidden] {
      display: none
    }

    .confirm-actions {
      display: flex;
      gap: 10px;
      justify-content: flex-end;
      flex-wrap: wrap;
      margin-top: 14px
    }

    /* details */
    .facts {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
      gap: 10px;
      margin: 0 0 14px
    }

    .facts div {
      background: var(--bg);
      border-radius: 8px;
      padding: 8px 12px
    }

    .facts dt {
      font-size: .75rem;
      font-weight: 700;
      color: var(--muted);
      text-transform: uppercase;
      letter-spacing: .4px
    }

    .facts dd {
      margin: 2px 0 0;
      font-weight: 600
    }

    .notice {
      border-radius: 8px;
      padding: 10px 12px;
      margin: 0 0 12px;
      font-size: .93rem
    }

    .notice-info {
      background: #f1ecf8;
      border: 1px solid #cbb8e6
    }

    .notice-warn {
      background: var(--warn-l);
      border: 1px solid #f0c27b;
      color: #4a2d00
    }

    .notice-ok {
      background: var(--ok-l);
      border: 1px solid #9fd29a
    }

    .notice ul {
      margin: 6px 0 0;
      padding-left: 20px
    }

    .about h3,
    .other h3 {
      font-size: 1rem;
      margin: 14px 0 6px;
      color: var(--navy)
    }

    .about p {
      margin: 0 0 10px
    }

    .about .soon {
      color: var(--muted);
      font-style: italic
    }

    details.wf {
      margin-top: 8px;
      border: 1px solid var(--line);
      border-radius: 8px;
      padding: 8px 12px
    }

    details.wf summary {
      cursor: pointer;
      font-weight: 600;
      color: var(--blue-d)
    }

    details.wf ul {
      margin: 8px 0 2px;
      padding-left: 20px;
      columns: 2 240px
    }

    .other-list {
      display: flex;
      flex-wrap: wrap;
      gap: 6px
    }

    .other-list .btn {
      padding: 6px 10px;
      font-size: .88rem
    }

    .role-inline {
      display: flex;
      align-items: center;
      gap: 8px;
      margin-right: auto;
      font-weight: 600;
      font-size: .9rem;
      flex-wrap: wrap
    }

    .role-inline select {
      padding: 8px;
      border: 1px solid #aeb5bf;
      border-radius: 7px;
      max-width: 280px;
      font-weight: 400
    }

    /* pending list */
    .pend {
      list-style: none;
      margin: 0;
      padding: 0;
      display: grid;
      gap: 8px
    }

    .pend li {
      display: grid;
      grid-template-columns: 1fr auto;
      gap: 8px;
      align-items: center;
      border: 1px solid var(--line);
      border-left: 5px solid var(--ok);
      border-radius: 8px;
      padding: 10px 12px
    }

    .pend .what {
      font-weight: 700
    }

    .pend .what .pill {
      margin-left: 6px;
      vertical-align: 1px
    }

    .pend .when {
      font-weight: 600;
      color: var(--navy);
      font-size: .9rem
    }

    .pend .where {
      color: var(--muted);
      font-size: .88rem
    }

    .pend .open {
      background: none;
      border: 0;
      padding: 0;
      text-align: left;
      cursor: pointer;
      color: inherit
    }

    .pend .open>span {
      display: block
    }

    .pend .open:hover .what {
      text-decoration: underline
    }

    details.next {
      margin-top: 14px;
      font-size: .92rem;
      color: #333;
      border-top: 1px solid var(--line);
      padding-top: 10px
    }

    details.next summary {
      cursor: pointer;
      font-weight: 600;
      color: var(--blue-d)
    }

    details.next ol {
      margin: 8px 0 0;
      padding-left: 20px
    }

    .cart-total {
      margin-right: auto;
      font-weight: 700;
      color: var(--navy)
    }

    /* footer */
    .site-footer {
      background: var(--night);
      color: #c9d3e0;
      border-top: 4px solid var(--gold);
      font-size: .92rem;
      margin-top: 12px
    }

    .foot-grid {
      display: grid;
      grid-template-columns: repeat(4, minmax(0, 1fr));
      gap: 28px;
      padding-top: 28px;
      padding-bottom: 22px
    }

    .site-footer h2 {
      color: #fff;
      font-size: 1.02rem;
      margin: 0 0 10px
    }

    .site-footer p {
      margin: 0 0 10px
    }

    .site-footer ul,
    .site-footer ol {
      margin: 0;
      padding-left: 18px;
      display: grid;
      gap: 7px
    }

    .site-footer ul.plain {
      list-style: none;
      padding-left: 0
    }

    .site-footer a {
      color: #8fd3ff
    }

    .site-footer a:hover {
      color: #fff
    }

    .fl {
      display: block;
      font-size: .75rem;
      text-transform: uppercase;
      letter-spacing: .06em;
      color: #9fb0c5
    }

    .foot-btn {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      margin-top: 12px;
      background: var(--gold);
      color: var(--night) !important;
      font-weight: 700;
      border-radius: 8px;
      padding: 9px 14px;
      text-decoration: none
    }

    .foot-btn:hover {
      filter: brightness(1.06)
    }

    .team-logo {
      display: block;
      width: 230px;
      height: auto;
      margin: 2px 0 12px
    }

    .fine {
      font-size: .82rem;
      color: #9fb0c5
    }

    .foot-bottom {
      border-top: 1px solid rgba(255, 255, 255, .12);
      padding-top: 14px;
      padding-bottom: 18px;
      display: flex;
      flex-wrap: wrap;
      gap: 8px 28px;
      justify-content: space-between;
      align-items: center;
      font-size: .8rem;
      color: #9fb0c5
    }

    .foot-view {
      padding: 5px 10px;
      font-size: .8rem
    }

    /* toast */
    .toast {
      position: fixed;
      left: 50%;
      bottom: 22px;
      transform: translateX(-50%) translateY(30px);
      opacity: 0;
      background: #1b1b1b;
      color: #fff;
      padding: 10px 16px;
      border-radius: 8px;
      box-shadow: 0 6px 20px rgba(0, 0, 0, .3);
      transition: .25s;
      z-index: 50;
      max-width: calc(100vw - 32px);
      pointer-events: none
    }

    .toast.show {
      opacity: 1;
      transform: translateX(-50%) translateY(0)
    }

    /* dark mode (footer toggle; never saved) */
    body:not(.dark) .ico-sun,
    body.dark .ico-moon {
      display: none
    }

    body.dark {
      color-scheme: dark;
      --bg: #0d1520;
      --card: #17212e;
      --ink: #e4e9f0;
      --muted: #a2adbb;
      --line: #2c394a;
      --blue-l: #1b2f46;
      --blue-d: #8ec5f2;
      --ok: #5cc47a;
      --ok-l: #16301f;
      --warn: #ffc46b;
      --warn-l: #36270f;
      --danger: #ff8c8c;
      --multi: #c9adf3
    }

    body.dark.phone {
      background: #05080d
    }

    body.dark .appbar {
      background: #0a111b;
      border-bottom-color: var(--line)
    }

    body.dark .va-logo {
      background: #fff;
      border-radius: 6px;
      padding: 3px 8px;
      box-sizing: content-box;
      height: 40px
    }

    body.dark :is(.btn:not(.btn-primary, .btn-active, .btn-on-dark), .field input, .field select, .psec select, .cal-day, .chip, .role-btn, .topic-btn, .role-search, .panel-head, .skip),
    body.dark dialog {
      background: var(--card);
      color: var(--ink)
    }

    body.dark .btn:not(.btn-primary, .btn-active, .btn-on-dark) {
      color: var(--blue-d)
    }

    body.dark .btn-remove {
      color: var(--danger);
      border-color: #6b2c2c
    }

    body.dark :is(.btn:not(.btn-primary, .btn-active, .btn-on-dark), .role-btn, .topic-btn, .chip):hover {
      background: var(--blue-l)
    }

    body.dark .btn-remove:hover {
      background: #3a1b1b
    }

    body.dark .btn-primary:hover {
      background: #005a96
    }

    body.dark :is(.field input, .field select, .psec select) {
      border-color: #46546a
    }

    body.dark :is(.day-head, .sess-time, .panel-head h2, .dlg-head h2, .about h3, .other h3, .pend .when, .cart-total, .skip) {
      color: #cfe2f7
    }

    body.dark .day {
      background: #121c29
    }

    body.dark .day.none {
      background: #0f1823
    }

    body.dark .sess.added {
      background: #14261b
    }

    body.dark .sess.cont {
      background: #121a25;
      border-left-color: #5d6b7c
    }

    body.dark .sess-days,
    body.dark .pill-multi,
    body.dark .notice-info {
      background: #271d3b;
      color: #dccbf7;
      border-color: #4b3a6e
    }

    body.dark .pill-roles {
      background: #243041;
      color: #c9d2de
    }

    body.dark .af-chip {
      border-color: #2f567a
    }

    body.dark .af-chip:hover {
      background: #24405f
    }

    body.dark .cal-day.lv1 {
      background: #1a2c42
    }

    body.dark .cal-day.lv2 {
      background: #20405f
    }

    body.dark .cal-day.lv3 {
      background: #2a5683
    }

    body.dark :is(.cal-day.sel, .chip[aria-pressed="true"], .cal-dow[aria-pressed="true"], .cal-week[aria-pressed="true"]) {
      background: var(--blue);
      border-color: var(--blue);
      color: #fff
    }

    body.dark .check {
      border-bottom-color: var(--line)
    }

    body.dark .check input {
      accent-color: var(--blue)
    }

    body.dark .dlg-foot {
      background: #111a26
    }

    body.dark .notice-warn {
      border-color: #6b4a17;
      color: #ffdca6
    }

    body.dark .notice-ok {
      border-color: #2f6b3d
    }

    body.dark .empty {
      border-color: #46546a
    }

    /* responsive (container queries also drive the phone-sized view) */
    @container page (max-width:1180px) {
      .foot-grid {
        grid-template-columns: repeat(2, minmax(0, 1fr))
      }
    }

    @container page (max-width:1000px) {
      .layout.with-panel {
        grid-template-columns: minmax(0, 1fr)
      }

      .panel {
        position: static;
        max-height: none;
        order: -1
      }
    }

    @container page (max-width:760px) {
      .hero-art {
        height: 180px
      }
    }

    @container page (max-width:640px) {
      .wrap {
        padding-left: 14px;
        padding-right: 14px
      }

      .va-logo {
        height: 38px
      }

      .appbar-actions {
        width: 100%;
        margin-left: 0;
        gap: 6px
      }

      .appbar-actions .btn {
        flex: 1 1 0;
        padding: 7px 10px;
        font-size: .9rem;
        white-space: nowrap
      }

      .appbar-actions .role-chip {
        flex-basis: 100%;
        max-width: none
      }

      .hero {
        background: var(--night)
      }

      .hero-in {
        grid-template-columns: minmax(0, 1fr)
      }

      .hero-text {
        padding-bottom: 6px
      }

      .hero-art {
        height: auto;
        width: 100%;
        max-width: 310px;
        justify-self: center
      }

      .steps {
        flex-direction: column;
        gap: 6px
      }

      .filters {
        width: 100%
      }

      .field-sort,
      .field-class {
        width: 100%
      }

      .more-btn {
        width: 100%
      }

      .list {
        grid-template-columns: minmax(0, 1fr)
      }

      .foot-grid {
        grid-template-columns: minmax(0, 1fr);
        gap: 22px
      }
    }

    @container results (max-width:900px) {
      .week-grid {
        grid-template-columns: minmax(0, 1fr)
      }

      .day {
        background: none;
        padding: 0
      }

      .day.none {
        display: none
      }

      .day-head {
        font-size: 1.02rem;
        padding: 6px 2px 0;
        justify-content: flex-start;
        gap: 8px
      }

      .d-short {
        display: none
      }

      .d-long {
        display: inline
      }

      .day-list {
        grid-template-columns: repeat(auto-fill, minmax(280px, 1fr));
        gap: 10px
      }

      .day .sess {
        box-shadow: var(--shadow)
      }
    }

    @container dlg (max-width:560px) {

      .dlg-head,
      .dlg-body,
      .dlg-foot {
        padding-left: 16px;
        padding-right: 16px
      }

      .dlg-foot .btn {
        flex: 1 1 auto
      }

      .dlg-foot .note {
        width: 100%
      }

      .role-inline {
        width: 100%
      }

      .role-inline select {
        flex: 1;
        max-width: none
      }

      .pend li {
        grid-template-columns: 1fr
      }
    }

    @media (max-width:600px) {
      body:not(.phone) #viewBtn {
        display: none
      }
    }

    @media (prefers-reduced-motion:reduce) {
      * {
        transition: none !important
      }
    }

    @media print {

      .appbar,
      .filters,
      .panel,
      .site-footer,
      .active-filters {
        display: none
      }

      .hero {
        background: none;
        color: #000;
        border: 0
      }

      .hero-art {
        display: none
      }
    }
  </style>
</head>

<body>
  <a class="skip" href="#results">Skip to class list</a>
  <div class="page" id="page">

    <header class="appbar" id="appbar">
      <div class="wrap appbar-in">
        <a class="appbar-logo" href="https://www.va.gov/hines-health-care/" target="_blank" rel="noopener"
          title="Edward Hines Jr. VA Hospital on VA.gov">
          <img class="va-logo"
            src="__IMG_LOGO__"
            width="230" height="46"
            alt="U.S. Department of Veterans Affairs, Veterans Health Administration, Edward Hines Jr. VA Hospital">
        </a>
        <div class="appbar-actions">
          <button type="button" class="btn role-chip" id="roleChip">Choose your EHRM Role</button>
          <a class="btn btn-active" id="activeBtn" href="#" target="_blank" rel="noopener"
            title="Opens the Training App home screen in a new tab, where you can see and cancel your registrations">My
            Active Classes &#8599;</a>
          <button type="button" class="btn btn-primary" id="pendingBtn">
            <svg class="ico" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor"
              stroke-width="2" stroke-linecap="round" aria-hidden="true">
              <path d="M9 6h11M9 12h11M9 18h11" />
              <path d="M4 6l1 1 2-2M4 12l1 1 2-2M4 18l1 1 2-2" />
            </svg>
            My Class List <span class="count" id="pendingCount">0/6</span></button>
        </div>
      </div>
    </header>

    <section class="hero" id="hero">
      <div class="wrap hero-in">
        <div class="hero-text">
          <p class="eyebrow">Federal EHRM &middot; User Learning Lab</p>
          <h1>Learning Lab Class Registration</h1>
          <p class="hero-sub" id="heroSub">Edward Hines Jr. VA Hospital</p>
          <ol class="steps" aria-label="How registration works">
            <li>Select your <strong>'EHRM Role'</strong></li>
            <li>Browse schedule views & add classes/sessions to <strong>'My Class List'</strong> shopping cart</li>
            <li>Manage selected classes/sessions added to shopping cart, and click <strong>'Proceed to
                Checkout'</strong> button</li>
            <li>In newly launched checkout window, click <strong>'SUBMIT'</strong> button to reserve class/session seats
              or manage previous submissions.</li>
          </ol>
        </div>
        <img class="hero-art"
          src="__IMG_HERO__"
          width="397" height="240"
          alt="Race into the future: Federal EHR at Edward Hines Jr. VA Hospital, with the cheetah mascot sprinting in a racing suit">
      </div>
    </section>

    <main class="wrap" id="main">
      <section class="filters" aria-label="Find a class">
        <div class="field field-sort">
          <label for="fSort">Sort by</label>
          <select id="fSort" autocomplete="off">
            <option value="date">Date and time</option>
            <option value="name">Class name (A&ndash;Z)</option>
            <option value="loc">Location</option>
          </select>
        </div>
        <div class="field field-class">
          <label for="fClass">Class</label>
          <select id="fClass" autocomplete="off">
            <option value="">All classes</option>
          </select>
        </div>
        <button type="button" class="btn more-btn" id="moreBtn" aria-expanded="false" aria-controls="panel">
          <svg class="ico" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"
            stroke-linecap="round" aria-hidden="true">
            <path d="M4 6h9M17 6h3M4 12h3M11 12h9M4 18h11M19 18h1" />
            <circle cx="15" cy="6" r="2" />
            <circle cx="9" cy="12" r="2" />
            <circle cx="17" cy="18" r="2" />
          </svg>
          <span id="moreLabel">More filters</span> <span class="count" id="moreCount" hidden>0</span>
        </button>
      </section>
      <div class="active-filters" id="activeFilters" hidden></div>

      <div class="layout" id="layout">
        <div class="results-col">
          <div class="result-bar">
            <span id="resultCount" role="status" aria-live="polite"></span>
            <button type="button" class="link" id="clearFilters" hidden>Clear all filters</button>
          </div>
          <div id="results" tabindex="-1"></div>
          <p class="result-note">All times are Central Time (CST/CDT). Class times and rooms can change. Open seats are
            checked in the Training App when you check out.</p>
        </div>

        <aside class="panel" id="panel" aria-label="More filters" hidden>
          <div class="panel-head">
            <h2>More filters</h2>
            <div><button type="button" class="link" id="panelReset">Reset all</button><button type="button" class="x"
                id="panelClose" aria-label="Hide more filters">&times;</button></div>
          </div>
          <div class="psec">
            <h3><label for="fLoc">Location</label> <button type="button" class="link" data-reset="loc">Clear</button>
            </h3>
            <select id="fLoc" autocomplete="off">
              <option value="">In person and virtual</option>
              <option value="person">In person (Building 20)</option>
              <option value="virtual">Virtual (Microsoft Teams)</option>
            </select>
          </div>
          <div class="psec">
            <h3>Calendar <button type="button" class="link" data-reset="when">Clear</button></h3>
            <div id="cal"></div>
            <p class="hint">Select days, a whole week (left labels), or a weekday name to narrow the list. Numbers show
              matching sessions.</p>
          </div>
          <div class="psec">
            <h3>Class <small id="classCount"></small></h3>
            <label for="classSearch" class="sr-only">Find a class in this list</label>
            <input id="classSearch" class="class-search" type="search" placeholder="Find a class" autocomplete="off">
            <div class="checklist" id="classList"></div>
          </div>
          <div class="psec">
            <h3>Room <button type="button" class="link" data-reset="rooms">Clear</button></h3>
            <div class="chips" id="roomChips"></div>
          </div>
          <div class="psec">
            <h3>Class length</h3>
            <div class="chips" id="lenChips"></div>
          </div>
          <div class="psec opts">
            <h3>Options</h3>
            <label class="check"><input type="checkbox" autocomplete="off" data-opt="multiOnly"> Multi-day classes
              only</label>
            <label class="check"><input type="checkbox" autocomplete="off" data-opt="repeatOnly"> Classes offered on
              more than one date</label>
            <label class="check"><input type="checkbox" autocomplete="off" data-opt="hideClash"> Hide sessions that
              overlap My Class List</label>
            <label class="check"><input type="checkbox" autocomplete="off" data-opt="hidePending"> Hide classes already
              in My Class List</label>
          </div>
        </aside>
      </div>
    </main>

    <footer class="site-footer" id="help">
      <div class="wrap foot-grid">
        <section aria-labelledby="fHelp">
          <h2 id="fHelp">Need help?</h2>
          <p>Contact the Edward Hines Jr. VA Hospital EHRM team.</p>
          <ul class="plain">
            <li><span class="fl">Clinical Informatics help line</span><a href="tel:+17082022777">(708) 202-2777</a></li>
            <li><span class="fl">Email</span><a
                href="mailto:VHAHINInformaticsTrainingAndSupport@va.gov?subject=Learning%20Lab%20class%20registration">VHAHINInformaticsTrainingAndSupport@va.gov</a>
            </li>
          </ul>
          <a class="foot-btn" href="https://dvagov.sharepoint.com/sites/HinesEHRM" target="_blank" rel="noopener">Visit
            the Hines EHRM SharePoint site</a>
        </section>
        <section aria-labelledby="fBefore">
          <h2 id="fBefore">Before your class</h2>
          <ul>
            <li>Complete the TMS course <strong>EHRM Sandbox Login and Orientation Video</strong> (NFED #4686318).</li>
            <li>Watch for your Sandbox provisioning email from VA-Account-Provisioning_US@oracle.com.</li>
            <li>Log in to your assigned Sandbox web portal before class day to confirm your access.</li>
            <li>Still can&rsquo;t log in? Contact the national <a href="mailto:VAEHRMSandbox@va.gov">VA EHRM Sandbox
                team</a>.</li>
          </ul>
        </section>
        <section aria-labelledby="fHow">
          <h2 id="fHow">How registration works</h2>
          <ol>
            <li><strong>Shop:</strong> choose your EHRM role, then add up to 6 classes to <strong>My Class
                List</strong>.</li>
            <li><strong>Check out:</strong> open My Class List and select <strong>Proceed to Checkout</strong>. The
              Training App opens with your classes filled in and checks for open seats.</li>
            <li><strong>Finish:</strong> in the Training App, accept the agreement, review your classes, and press
              <strong>SUBMIT</strong>. You are registered when the app shows its confirmation screen.
            </li>
          </ol>
          <p class="fine" style="margin-top:10px">Already registered? Select <strong>My Active Classes</strong> at the
            top of this page to see or cancel your classes in the Training App.</p>
          <p class="fine" style="margin-top:6px">Need step-by-step help with pictures? <a href="userGuides/"
              target="_blank" rel="noopener">Read the registration user guide</a>.</p>
        </section>
        <section aria-labelledby="fAbout">
          <h2 id="fAbout" class="sr-only">About this tool</h2>
          <img class="team-logo"
            src="__IMG_TEAM__"
            width="230" height="42" alt="Hines Analytics">
          <p>This registration page was designed and built by <strong>Hines Analytics</strong> at Edward Hines Jr. VA
            Hospital to make EHRM Learning Lab classes easy to find and request.</p>
          <p class="fine">Developer: Kyle J. Coder, Health Informatics</p>
          <ul class="plain">
            <li><a id="footApp" href="#" target="_blank" rel="noopener">Open the Training App</a></li>
            <li><a href="userGuides/" target="_blank" rel="noopener">Registration user guide</a></li>
            <li><a href="https://github.com/KCoderVA/578-EHRM-TrainingBookingApp" target="_blank" rel="noopener">Project
                source code (GitHub)</a></li>
            <li><a href="https://github.com/KCoderVA/578-EHRM-TrainingBookingApp/blob/main/LICENSE" target="_blank"
                rel="noopener">Apache 2.0 License</a></li>
          </ul>
        </section>
      </div>
      <div class="wrap foot-bottom">
        <span id="footStats"></span>
        <button type="button" class="btn btn-on-dark foot-view" id="viewBtn" aria-pressed="false">
          <svg class="ico ico-phone" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor"
            stroke-width="2" stroke-linecap="round" aria-hidden="true">
            <rect x="7" y="2" width="10" height="20" rx="2" />
            <path d="M11 18h2" />
          </svg>
          <svg class="ico ico-desk" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor"
            stroke-width="2" stroke-linecap="round" aria-hidden="true">
            <rect x="2" y="4" width="20" height="13" rx="2" />
            <path d="M8 21h8M12 17v4" />
          </svg>
          <span class="view-label" id="viewLabel">Phone view</span>
        </button>
        <button type="button" class="btn btn-on-dark foot-view" id="themeBtn" aria-pressed="false">
          <svg class="ico ico-moon" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor"
            stroke-width="2" stroke-linecap="round" aria-hidden="true">
            <path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z" />
          </svg>
          <svg class="ico ico-sun" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor"
            stroke-width="2" stroke-linecap="round" aria-hidden="true">
            <circle cx="12" cy="12" r="4" />
            <path
              d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4" />
          </svg>
          <span id="themeLabel">Dark mode</span>
        </button>
        <span><a href="https://www.va.gov/hines-health-care/" target="_blank" rel="noopener">Edward Hines Jr. VA
            Hospital</a> &middot; 5000 S. 5th Avenue, Hines, IL 60141 &middot; <a href="https://www.va.gov/"
            target="_blank" rel="noopener">U.S. Department of Veterans Affairs</a></span>
      </div>
    </footer>
  </div>

  <!-- Role picker -->
  <dialog id="roleDlg" aria-labelledby="roleTitle">
    <div class="dlg">
      <div class="dlg-head">
        <div>
          <span class="role-step" id="roleStep" hidden></span>
          <h2 id="roleTitle">Which role are you training for?</h2>
          <p id="roleLead">Pick your EHRM role to see only the classes offered to it.</p>
        </div>
        <button type="button" class="x" id="roleClose" aria-label="Close" hidden>&times;</button>
      </div>
      <div class="dlg-body" id="rolePick">
        <div class="continue" id="roleContinue" hidden></div>
        <div id="roleStep1">
          <label for="roleSearch" class="sr-only">Search every role</label>
          <input id="roleSearch" class="role-search" type="search"
            placeholder="Already know your role? Search it (for example: scheduler, ICU, pharmacy)" autocomplete="off">
          <div class="role-hits" id="roleHits" hidden></div>
          <div class="topic-grid" id="topicGrid"></div>
        </div>
        <div id="roleStep2" hidden>
          <button type="button" class="btn role-back" id="roleBack">&lsaquo; All areas</button>
          <h3 class="topic-title" id="topicTitle"></h3>
          <div class="notice notice-info" id="topicNote" hidden></div>
          <div class="role-groups" id="roleGroups"></div>
        </div>
      </div>
      <div class="dlg-body" id="roleConfirm" hidden></div>
      <div class="dlg-foot" id="roleFoot">
        <span class="note">Just browsing? See every session, then choose a role when you add one.</span>
        <button type="button" class="btn" id="roleAllBtn" data-pick="*">Show all sessions</button>
      </div>
    </div>
  </dialog>

  <!-- Class details -->
  <dialog id="detailDlg" aria-labelledby="detailTitle">
    <div class="dlg">
      <div class="dlg-head">
        <div>
          <h2 id="detailTitle"></h2>
          <p id="detailSub"></p>
        </div>
        <button type="button" class="x" data-close aria-label="Close">&times;</button>
      </div>
      <div class="dlg-body" id="detailBody"></div>
      <div class="dlg-foot" id="detailFoot"></div>
    </div>
  </dialog>

  <!-- My Class List -->
  <dialog id="pendingDlg" aria-labelledby="pendingTitle">
    <div class="dlg">
      <div class="dlg-head">
        <div>
          <h2 id="pendingTitle">My Class List</h2>
          <p id="pendingSub"></p>
        </div>
        <button type="button" class="x" data-close aria-label="Close">&times;</button>
      </div>
      <div class="dlg-body" id="pendingBody"></div>
      <div class="dlg-foot" id="pendingFoot"></div>
    </div>
  </dialog>

  <div class="toast" id="toast" role="status" aria-live="polite"></div>

  <script>
    'use strict';
    const DATA = __DATA_JSON__;

    /* ---------- Training App deep link ----------
       Edit APP below if the app, environment, or constants ever change.
       Every parameter name here must match what the Power App reads with Param("..."). */
    const APP = {
      base: 'https://apps.gov.powerapps.us/play/e/default-e95f1b23-abaf-45ee-821d-b7ab251ab3bf/a/d0958d55-fe85-425c-83f6-03c659bf4079',
      tenantId: 'e95f1b23-abaf-45ee-821d-b7ab251ab3bf',
      version: '__EXPLORER_VERSION__',
      constants: { div: 'Edward Hines Jr. VA Hospital', cat: 'Super User Learning Lab', desk: 'Desk 1', asset: 'Desk' }
    };
    const MAX_PENDING = 6;   // keeps the registration link comfortably short
    const GLOBAL_KEYS = ['div', 'cat', 'desk', 'asset', 'src', 'ver'];
    const ALL = '*';         // role value for "show every session"; a role is chosen when a session is added
    const LS = { role: 'llRegistration_role', pending: 'llRegistration_pending', view: 'llRegistration_view' };

    /* ---------- helpers ---------- */
    const $ = s => document.querySelector(s);
    const esc = v => String(v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
    const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    const DAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
    const pd = iso => { const [y, m, d] = iso.split('-').map(Number); return new Date(y, m - 1, d); };
    const isoOf = dt => dt.getFullYear() + '-' + String(dt.getMonth() + 1).padStart(2, '0') + '-' + String(dt.getDate()).padStart(2, '0');
    const dayOf = iso => pd(iso).getDay();
    const addDays = (iso, n) => { const x = pd(iso); x.setDate(x.getDate() + n); return isoOf(x); };
    const mondayOf = iso => addDays(iso, -((dayOf(iso) + 6) % 7));
    const fmtDate = (iso, short) => {
      const d = pd(iso), w = DAYS[d.getDay()], mo = MONTHS[d.getMonth()];
      return (short ? w.slice(0, 3) : w) + ', ' + (short ? mo.slice(0, 3) : mo) + ' ' + d.getDate();
    };
    const fmtLen = m => { const h = Math.floor(m / 60), r = m % 60; return (h ? h + ' hr' + (h > 1 ? 's' : '') : '') + (h && r ? ' ' : '') + (r ? r + ' min' : ''); };
    const mins = hhmm => { const [h, m] = hhmm.split(':').map(Number); return h * 60 + m; };
    const plural = (n, w, p) => n + ' ' + (n === 1 ? w : (p || w + 's'));
    const toggleIn = (set, v) => { if (set.has(v)) set.delete(v); else set.add(v); };
    const byRoom = (a, b) => a.localeCompare(b, undefined, { numeric: true });
    function toast(msg) { const t = $('#toast'); t.textContent = msg; t.classList.add('show'); clearTimeout(toast.t); toast.t = setTimeout(() => t.classList.remove('show'), 3600); }
    // Every visit starts fresh: choices live in memory only and are gone when the page closes or reloads.
    const MEM = new Map();
    function store(k, v) { MEM.set(k, JSON.stringify(v)); }
    function recall(k) { try { return MEM.has(k) ? JSON.parse(MEM.get(k)) : null; } catch (e) { return null; } }
    // Removes choices that versions up to v7.1 saved in the browser. Only this page's keys: other kcoderva.github.io pages share the same storage.
    function purgeSaved() {
      ['localStorage', 'sessionStorage'].forEach(n => {
        try {
          const st = window[n];
          for (let i = st.length - 1; i >= 0; i--) { const k = st.key(i); if (k && k.indexOf('llRegistration') === 0) st.removeItem(k); }
        } catch (e) { }
      });
    }
    // Undo any form values the browser restored on reload or Back.
    function resetControls() {
      document.querySelectorAll('input[type=checkbox], input[type=radio]').forEach(el => { el.checked = false; });
      document.querySelectorAll('input[type=search], input[type=text]').forEach(el => { el.value = ''; });
      document.querySelectorAll('select').forEach(el => { el.selectedIndex = 0; });
    }

    /* ---------- data model ---------- */
    const ROLES = DATA.roles, S = DATA.sessions, DESC = DATA.desc, META = DATA.meta;
    const byKey = {}, byRun = {}, roleCount = ROLES.map(() => 0);
    S.forEach(s => {
      s.key = [s.sc, s.d, s.st, s.rnum].join('|');
      s.cls = s.grp || s.sc;                       // the days of a multi-day class share one class name
      s.roleNames = new Set(s.roles.map(i => ROLES[i]));
      s.where = s.virt ? s.loc + ' \u00b7 Microsoft Teams' : s.loc;
      byKey[s.key] = s;
      if (s.runId != null) (byRun[s.runId] ||= []).push(s);
    });
    /* Multi-day classes: people sign up through Day 1 only (s.first). Adding it puts every day (s.parts) in
       My Class List, and each day is sent to the Training App as its own session. Day 2+ sessions (s.cont) appear
       only as "continues from Day 1" cards that open the Day 1 details. */
    S.forEach(s => {
      s.parts = s.runId != null ? byRun[s.runId].slice().sort((a, b) => a.day - b.day) : [s];
      s.first = s.parts[0];
      s.cont = s.first !== s;
      if (!s.cont) s.roles.forEach(i => roleCount[i]++);
    });
    const ENTRIES = S.filter(s => !s.cont);
    const LENS = [['short', 'Up to 2 hours'], ['mid', '2 to 4 hours'], ['long', 'More than 4 hours']];
    const lenOf = s => s.dur <= 120 ? 'short' : s.dur <= 240 ? 'mid' : 'long';
    // Session times are Central; tz is CST or CDT for that date.
    const tm = x => esc(x.stx) + ' &ndash; ' + esc(x.etx) + ' <abbr class="tz" title="Central Time">' + x.tz + '</abbr>';
    const tmText = x => x.stx + ' \u2013 ' + x.etx + ' ' + x.tz;
    const OPTS = { multiOnly: 'Multi-day classes only', repeatOnly: 'Offered on more than one date', hideClash: 'Hiding overlaps with my list', hidePending: 'Hiding classes on my list' };
    const cmpDate = (a, b) => a.d.localeCompare(b.d) || a.st.localeCompare(b.st) || a.cls.localeCompare(b.cls);
    const SORTS = {
      date: cmpDate,
      name: (a, b) => a.cls.localeCompare(b.cls) || cmpDate(a, b),
      loc: (a, b) => byRoom(a.loc, b.loc) || cmpDate(a, b)
    };

    const state = {
      role: null, pending: [], phone: false, dark: false, panel: false,
      dates: new Set(), loc: '', sort: 'date',
      classes: new Set(), rooms: new Set(), lens: new Set(), dows: new Set(),
      multiOnly: false, repeatOnly: false, hideClash: false, hidePending: false
    };
    const isAll = () => state.role === ALL;
    const hasRole = () => state.role != null && !isAll();
    const inScope = s => state.role == null || isAll() || s.first.roleNames.has(state.role);

    function loadState() {
      const r = recall(LS.role);
      if (r === ALL || (typeof r === 'string' && ROLES.includes(r))) state.role = r;
      state.phone = recall(LS.view) === 'phone';
      const p = recall(LS.pending);
      if (hasRole() && Array.isArray(p)) state.pending = normalizePending(p);
    }
    function saveState() { store(LS.role, state.role); store(LS.pending, state.pending); store(LS.view, state.phone ? 'phone' : 'full'); }
    // Keeps every day of a multi-day class together and drops sessions no longer offered to the role.
    function normalizePending(keys) {
      const out = [], seen = new Set();
      keys.forEach(k => {
        const f = byKey[k] && byKey[k].first;
        if (!f || seen.has(f.key) || !f.roleNames.has(state.role)) return;
        const all = f.parts.map(x => x.key);
        if (out.length + all.length > MAX_PENDING) return;
        seen.add(f.key); out.push(...all);
      });
      return out;
    }
    const pendingSessions = () => state.pending.map(k => byKey[k]).filter(Boolean).sort(cmpDate);
    function pendingClasses() { const out = []; pendingSessions().forEach(p => { if (!out.includes(p.first)) out.push(p.first); }); return out; }
    const isPending = s => state.pending.includes(s.key);

    function clashes(s) {
      const f = s.first, own = new Set(f.parts.map(x => x.key)), out = [];
      pendingSessions().forEach(p => {
        if (own.has(p.key)) return;
        if (f.parts.some(d => p.d === d.d && mins(p.st) < mins(d.et) && mins(d.st) < mins(p.et))) out.push(p);
      });
      return out;
    }
    const sameClassPending = s => pendingClasses().filter(f => f !== s.first && f.cls === s.cls);

    function addSession(s, prefix) {
      const f = s.first, add = f.parts.filter(x => !isPending(x));
      if (state.pending.length + add.length > MAX_PENDING) {
        toast('My Class List holds up to ' + MAX_PENDING + ' sessions. Remove one, or check out the classes already in it first.');
        return false;
      }
      state.pending.push(...add.map(x => x.key)); saveState(); refresh();
      toast((prefix || '') + (add.length > 1 ? 'Added all ' + add.length + ' days of ' + f.cls : 'Added ' + f.cls) + ' to My Class List (' + state.pending.length + ' of ' + MAX_PENDING + ').');
      return true;
    }
    function removeSession(s) {
      const f = s.first, drop = new Set(f.parts.map(x => x.key));
      state.pending = state.pending.filter(k => !drop.has(k)); saveState(); refresh();
      toast(f.parts.length > 1 ? 'Removed all ' + f.parts.length + ' days of ' + f.cls + '.' : 'Removed ' + f.cls + ' from My Class List.');
    }
    function switchTo(s) {
      const f = s.first;
      const freed = new Set(sameClassPending(f).flatMap(o => o.parts.map(x => x.key)));
      const keep = state.pending.filter(k => !freed.has(k));
      const add = f.parts.map(x => x.key).filter(k => !keep.includes(k));
      if (keep.length + add.length > MAX_PENDING) { toast('Not enough room in My Class List to switch dates.'); return; }
      state.pending = keep.concat(add); saveState(); refresh();
      toast('Switched to ' + f.parts.map(x => fmtDate(x.d, true)).join(' + ') + '.');
    }

    /* ---------- registration link ----------
       ACTIVE METHOD (long parameters, same contract as Explorer v5 and v6):
         ?tenantId=...&n=<count>&sc=...&role=...&d=...   item 2 uses sc_2, role_2, d_2 ... up to item 6.
         div, cat, desk, asset, src and ver are sent once (item 1 only). Blank values are skipped.
         Every day of a multi-day class is its own item (grp, day, days and run tie the days together). */
    function sessionParams(s, role) {
      const h = Math.floor(s.dur / 60), m = s.dur % 60;
      return {
        sc: s.sc, role: role,
        d: s.d, ed: s.d, st: s.st, et: s.et, sdt: s.d + 'T' + s.st, edt: s.d + 'T' + s.et,
        dow: s.dow, stx: s.stx, etx: s.etx,
        dur: s.dur, durtxt: h + ' hours ' + m + ' minutes',
        bn: s.bn, bnum: s.bnum, rn: s.rn, rnum: s.rnum, fl: s.fl, loc: s.loc, cap: s.cap,
        qty: s.qty,
        grp: s.grp || '', day: s.day || '', days: s.days || '', run: s.run || '',
        div: APP.constants.div, cat: APP.constants.cat, desk: APP.constants.desk, asset: APP.constants.asset,
        key: [s.sc, role, s.d, s.st, s.rnum].join('|'), src: 'html', ver: APP.version
      };
    }
    function buildRegistrationUrl(items) {
      const parts = ['n=' + items.length];
      items.forEach(({ s, role }, i) => {
        const n = i + 1, p = sessionParams(s, role);
        Object.entries(p).forEach(([k, v]) => {
          if (n > 1 && GLOBAL_KEYS.includes(k)) return;
          if (v === '' || v == null) return;
          parts.push((n > 1 ? k + '_' + n : k) + '=' + encodeURIComponent(v));
        });
      });
      return APP.base + '?tenantId=' + APP.tenantId + '&' + parts.join('&');
    }
    /* ALTERNATE METHOD (short parameters) - INACTIVE.
       To switch: comment out the active buildRegistrationUrl above and uncomment this one (same name, same input).
       Sends only what the app needs to find each row in the MasterScheduleList SharePoint list:
         ?tenantId=...&src=html&ver=<version>&role=<role>&n=<count>&sc1=<scenario>&dt1=<TrainingCombinedDateTime_text>&loc1=<location> ... sc6/dt6/loc6
       The app rebuilds each list Title as  role & " --- " & sc & " --- " & dt  and runs
       LookUp(MasterScheduleList, Title = ...) to get every other field (dates, room, capacity, etc.).
    function buildRegistrationUrl(items){
      const enc = encodeURIComponent;
      const parts = ['src=html', 'ver='+enc(APP.version), 'role='+enc(items.length ? items[0].role : ''), 'n='+items.length];
      items.forEach(({s}, i) => { const n = i+1;
        parts.push('sc'+n+'='+enc(s.sc), 'dt'+n+'='+enc(s.dt), 'loc'+n+'='+enc(s.loc));
      });
      return APP.base + '?tenantId=' + APP.tenantId + '&' + parts.join('&');
    }
    */
    const registrationUrl = () => buildRegistrationUrl(pendingSessions().map(s => ({ s, role: state.role })));

    /* ---------- filtering ---------- */
    let ctx = null;   // per-render cache
    function buildCtx() {
      const scope = state.role == null ? [] : ENTRIES.filter(inScope);
      const offers = {}; scope.forEach(s => { offers[s.cls] = (offers[s.cls] || 0) + 1; });
      const pc = pendingClasses();
      ctx = {
        scope, offers,
        pendFirst: new Set(pc.map(f => f.key)), pendCls: new Set(pc.map(f => f.cls))
      };
    }
    function whenOk(s, skip) {
      if (skip !== 'dates' && state.dates.size && !state.dates.has(s.d)) return false;
      if (skip !== 'dows' && state.dows.size && !state.dows.has(dayOf(s.d))) return false;
      return true;
    }
    // skip leaves one filter out so its own options can show how many sessions each choice would give.
    function matches(s, skip) {
      if (skip !== 'when' && !whenOk(s, skip)) return false;
      if (state.loc && (state.loc === 'virtual') !== !!s.virt) return false;
      if (skip !== 'classes' && state.classes.size && !state.classes.has(s.cls)) return false;
      if (skip !== 'rooms' && state.rooms.size && !state.rooms.has(s.loc)) return false;
      if (skip !== 'lens' && state.lens.size && !state.lens.has(lenOf(s))) return false;
      if (state.multiOnly && s.parts.length < 2) return false;
      if (state.repeatOnly && (ctx.offers[s.cls] || 0) < 2) return false;
      if (state.hideClash && !ctx.pendFirst.has(s.key) && clashes(s).length) return false;
      if (state.hidePending && ctx.pendCls.has(s.cls)) return false;
      return true;
    }
    const visibleEntries = () => ctx.scope.filter(s => matches(s)).sort(SORTS[state.sort]);
    const visibleConts = () => S.filter(s => s.cont && inScope(s) && whenOk(s) && matches(s.first, 'when'));
    function facet(skip, keyOf) { const c = {}; ctx.scope.forEach(s => { if (matches(s, skip)) { const k = keyOf(s); c[k] = (c[k] || 0) + 1; } }); return c; }
    // Classes are left out: they are usually picked from the Class drop-down on the main filter bar.
    const panelCount = () => state.rooms.size + state.lens.size + state.dows.size + (state.dates.size ? 1 : 0) + (state.loc ? 1 : 0) + Object.keys(OPTS).filter(k => state[k]).length;
    const anyFilter = () => !!(state.classes.size || panelCount());
    function resetPanelFilters() {
      state.loc = '';
      ['dates', 'classes', 'rooms', 'lens', 'dows'].forEach(k => state[k].clear());
      Object.keys(OPTS).forEach(k => { state[k] = false; });
      $('#classSearch').value = '';
    }
    const resetFilters = resetPanelFilters;
    function pruneFilters() {
      const scope = ENTRIES.filter(inScope);
      const keep = (set, vals) => [...set].forEach(v => { if (!vals.has(v)) set.delete(v); });
      keep(state.dates, new Set(scope.map(s => s.d)));
      keep(state.classes, new Set(scope.map(s => s.cls)));
      keep(state.rooms, new Set(scope.map(s => s.loc)));
    }
    function unset(f, v) {
      if (f === 'opt') state[v] = false;
      else if (f === 'loc') state.loc = '';
      else if (f === 'dows') state.dows.delete(+v);
      else state[f].delete(v);
    }
    function resetFacet(k) {
      if (k === 'when') { state.dates.clear(); state.dows.clear(); }
      else if (k === 'loc') state.loc = '';
      else state[k].clear();
    }

    /* ---------- rendering ---------- */
    function refresh() {
      buildCtx();
      renderHeader(); renderQuick(); renderActive(); renderList();
      if (state.panel) renderPanel();
      if ($('#detailDlg').open) renderDetail(byKey[$('#detailDlg').dataset.key]);
      if ($('#pendingDlg').open) renderPending();
    }
    function renderHeader() {
      const chip = $('#roleChip');
      chip.textContent = state.role == null ? 'Choose your role' : isAll() ? 'Role: All roles' : 'Role: ' + state.role;
      chip.title = state.role == null ? 'Choose your role' : isAll() ? 'Showing every session. Select to choose your role.' : 'Your role: ' + state.role + ' (select to change)';
      $('#pendingCount').textContent = state.pending.length + '/' + MAX_PENDING;
    }
    function renderQuick() {
      const names = [...new Set(ctx.scope.map(s => s.cls))].sort((a, b) => a.localeCompare(b)), sel = $('#fClass');
      let h = '<option value="">All classes (' + names.length + ')</option>';
      if (state.classes.size > 1) h += '<option value="__multi">' + state.classes.size + ' classes selected</option>';
      sel.innerHTML = h + names.map(n => '<option value="' + esc(n) + '">' + esc(n) + '</option>').join('');
      sel.value = state.classes.size > 1 ? '__multi' : state.classes.size ? [...state.classes][0] : '';
      $('#fLoc').value = state.loc; $('#fSort').value = state.sort;
      const n = panelCount(), badge = $('#moreCount');
      badge.textContent = n; badge.hidden = !n;
      $('#moreBtn').setAttribute('aria-expanded', String(state.panel));
      $('#moreLabel').textContent = state.panel ? 'Hide filters' : 'More filters';
    }
    function renderActive() {
      const chips = [];
      if (state.loc) chips.push(['loc', state.loc, state.loc === 'virtual' ? 'Virtual only' : 'In person only']);
      [...state.dates].sort().forEach(d => chips.push(['dates', d, fmtDate(d, true)]));
      [...state.dows].sort().forEach(d => chips.push(['dows', d, DAYS[d] + 's only']));
      [...state.classes].sort().forEach(c => chips.push(['classes', c, c]));
      [...state.rooms].sort(byRoom).forEach(r => chips.push(['rooms', r, r]));
      LENS.forEach(([k, l]) => { if (state.lens.has(k)) chips.push(['lens', k, l]); });
      Object.entries(OPTS).forEach(([k, l]) => { if (state[k]) chips.push(['opt', k, l]); });
      const box = $('#activeFilters');
      box.hidden = !chips.length;
      box.innerHTML = chips.length ? '<span class="af-label">Filters:</span>'
        + chips.map(([f, v, l]) => '<button type="button" class="af-chip" data-unset="' + f + '" data-val="' + esc(v) + '" aria-label="Remove filter: ' + esc(l) + '">' + esc(l) + ' <span aria-hidden="true">&times;</span></button>').join('')
        + '<button type="button" class="link" data-clear>Clear all filters</button>' : '';
    }
    function card(s, withDate) {
      const added = ctx.pendFirst.has(s.key), multi = s.parts.length > 1, clash = !added && clashes(s).length;
      const tags = [];
      if (multi) tags.push('<span class="pill pill-multi">' + s.parts.length + '-day class</span>');
      if (s.virt) tags.push('<span class="pill pill-virtual">Virtual &middot; Teams</span>');
      if (isAll()) tags.push('<span class="pill pill-roles">' + plural(s.roles.length, 'role') + '</span>');
      if (added) tags.push('<span class="pill pill-ok">&#10003; In My Class List</span>');
      else if (clash) tags.push('<span class="pill pill-warn">Overlaps My Class List</span>');
      const later = multi ? '<span class="sess-days">' + s.parts.slice(1).map(x => '+ Day ' + x.day + ': ' + esc(fmtDate(x.d, true)) + ', ' + tm(x)).join('<br>') + '</span>' : '';
      return '<button type="button" class="sess' + (multi ? ' multi' : '') + (added ? ' added' : '') + '" data-id="' + s.id + '">'
        + '<span class="sess-when"><span class="sess-time">' + (withDate ? esc(fmtDate(s.d, true)) + ' &middot; ' : '') + (multi ? 'Day 1: ' : '') + tm(s) + '</span>'
        + '<span class="sess-len">' + fmtLen(s.dur) + '</span></span>'
        + '<span class="sess-name">' + esc(s.cls) + '</span>'
        + '<span class="sess-meta">' + esc(s.where) + '</span>' + later
        + (tags.length ? '<span class="sess-tags">' + tags.join('') + '</span>' : '') + '</button>';
    }
    function contCard(c) {
      const f = c.first, added = ctx.pendFirst.has(f.key);
      return '<button type="button" class="sess cont' + (added ? ' added' : '') + '" data-id="' + f.id + '" aria-label="'
        + esc(c.cls + ', day ' + c.day + ' of ' + f.parts.length + '. Sign up through day 1 on ' + fmtDate(f.d) + '.') + '">'
        + '<span class="sess-when"><span class="sess-time">Day ' + c.day + ': ' + tm(c) + '</span><span class="pill pill-multi">Day ' + c.day + ' of ' + f.parts.length + '</span></span>'
        + '<span class="sess-name">' + esc(c.cls) + '</span>'
        + '<span class="sess-meta">' + esc(c.where) + '</span>'
        + '<span class="sess-days">' + (added ? '&#10003; In My Class List with Day 1' : 'Continues from Day 1 on ' + esc(fmtDate(f.d, true)) + '. Sign up through Day 1.') + '</span></button>';
    }
    function renderList() {
      const box = $('#results');
      if (state.role == null) {
        box.innerHTML = '<div class="empty">Choose your role to see your classes. <button type="button" class="link" data-role-open>Choose role</button></div>';
        $('#resultCount').textContent = ''; $('#clearFilters').hidden = true; return;
      }
      const list = visibleEntries(), conts = state.sort === 'date' ? visibleConts() : [];
      const total = ctx.scope.length, active = anyFilter(), who = isAll() ? 'all roles' : esc(state.role);
      $('#clearFilters').hidden = !active;
      $('#resultCount').innerHTML = (active ? 'Showing <strong>' + list.length + '</strong> of ' + plural(total, 'class session') : '<strong>' + plural(total, 'class session') + '</strong> offered') + ' for ' + who;
      if (!list.length && !conts.length) { box.innerHTML = '<div class="empty">No sessions match these filters. <button type="button" class="link" data-clear>Clear all filters</button></div>'; return; }
      if (state.sort !== 'date') { box.innerHTML = '<div class="list">' + list.map(s => card(s, true)).join('') + '</div>'; return; }
      // Week board: a row per week and a column per weekday; Day 2+ of a multi-day class sits in its own day's column.
      const days = {};
      list.concat(conts).forEach(s => (days[s.d] ||= []).push(s));
      const cols = weekCols();
      box.innerHTML = [...new Set(Object.keys(days).map(mondayOf))].sort().map(m => {
        const cells = cols.map(c => {
          const d = addDays(m, (c + 6) % 7), items = (days[d] || []).sort(cmpDate), n = items.filter(s => !s.cont).length;
          return '<section class="day' + (items.length ? '' : ' none') + '" aria-label="' + esc(fmtDate(d)) + '">'
            + '<h3 class="day-head"><span><span class="d-short">' + esc(fmtDate(d, true)) + '</span><span class="d-long">' + esc(fmtDate(d)) + '</span></span>'
            + '<small>' + (n ? plural(n, 'session') : items.length ? 'continuing class' : '') + '</small></h3>'
            + (items.length ? '<div class="day-list">' + items.map(s => s.cont ? contCard(s) : card(s, false)).join('') + '</div>' : '<p class="day-empty">No sessions</p>')
            + '</section>';
        }).join('');
        return '<section class="week" aria-label="' + esc(weekLabel(m)) + '"><h2 class="week-head">' + esc(weekLabel(m)) + '</h2>'
          + '<div class="week-grid" style="--cols:' + cols.length + '">' + cells + '</div></section>';
      }).join('');
    }
    // Monday-Friday, plus the weekend only if some class falls on one.
    const weekCols = () => S.some(s => inScope(s) && dayOf(s.d) % 6 === 0) ? [1, 2, 3, 4, 5, 6, 0] : [1, 2, 3, 4, 5];
    const weekLabel = m => 'Week of ' + MONTHS[pd(m).getMonth()] + ' ' + pd(m).getDate();

    /* ---------- filter panel ---------- */
    function renderPanel() {
      renderCalendar(); renderClassList(); renderChips();
      document.querySelectorAll('[data-opt]').forEach(i => { i.checked = !!state[i.dataset.opt]; });
    }
    function renderCalendar() {
      const box = $('#cal'), has = new Set(ctx.scope.map(s => s.d));
      const span = [...new Set(S.filter(inScope).map(s => s.d))].sort();
      if (!span.length) { box.innerHTML = ''; return; }
      const counts = facet('dates', s => s.d);
      const cols = weekCols();
      let h = '<div class="cal" style="--cols:' + cols.length + '"><span></span>'
        + cols.map(c => '<button type="button" class="cal-dow" data-dow="' + c + '" aria-pressed="' + state.dows.has(c) + '" title="Only ' + DAYS[c] + 's">' + DAYS[c].slice(0, 3) + '</button>').join('');
      for (let m = mondayOf(span[0]); m <= span[span.length - 1]; m = addDays(m, 7)) {
        const wdates = cols.map(c => addDays(m, (c + 6) % 7)), wk = pd(m);
        const avail = wdates.filter(d => has.has(d)), on = avail.length > 0 && avail.every(d => state.dates.has(d));
        h += '<button type="button" class="cal-week" data-week="' + avail.join(',') + '" aria-pressed="' + on + '"' + (avail.length ? '' : ' disabled')
          + ' title="Select the week of ' + esc(fmtDate(m)) + '">' + MONTHS[wk.getMonth()].slice(0, 3) + ' ' + wk.getDate() + '</button>';
        h += wdates.map(d => {
          const n = counts[d] || 0, sel = state.dates.has(d), dd = pd(d).getDate();
          if (!has.has(d)) return '<span class="cal-day off" aria-hidden="true">' + dd + '</span>';
          return '<button type="button" class="cal-day lv' + (n ? (n < 4 ? 1 : n < 8 ? 2 : 3) : 0) + (sel ? ' sel' : '') + '" data-cal="' + d + '" aria-pressed="' + sel + '"'
            + ' aria-label="' + esc(fmtDate(d)) + ': ' + plural(n, 'session') + '"' + (n || sel ? '' : ' disabled') + '><b>' + dd + '</b><small>' + (n || '') + '</small></button>';
        }).join('');
      }
      box.innerHTML = h + '</div>';
    }
    function renderClassList() {
      const list = $('#classList'), top = list.scrollTop, counts = facet('classes', s => s.cls);
      const q = $('#classSearch').value.trim().toLowerCase();
      const names = [...new Set(ctx.scope.map(s => s.cls))].sort((a, b) => a.localeCompare(b)).filter(n => !q || n.toLowerCase().includes(q));
      list.innerHTML = names.length ? names.map(n => {
        const c = counts[n] || 0;
        return '<label class="check' + (c ? '' : ' zero') + '"><input type="checkbox" data-class="' + esc(n) + '"' + (state.classes.has(n) ? ' checked' : '') + '><span>' + esc(n) + '</span><small>' + c + '</small></label>';
      }).join('')
        : '<p class="check muted">No classes match.</p>';
      list.scrollTop = top;
      $('#classCount').innerHTML = state.classes.size ? state.classes.size + ' selected &middot; <button type="button" class="link" data-reset="classes">Clear</button>' : '';
    }
    function chip(f, v, label, n) {
      const on = state[f].has(v);
      return '<button type="button" class="chip" data-facet="' + f + '" data-val="' + esc(v) + '" aria-pressed="' + on + '"' + (n || on ? '' : ' disabled') + '>' + esc(label) + '<small>' + n + '</small></button>';
    }
    function renderChips() {
      const rc = facet('rooms', s => s.loc), lc = facet('lens', lenOf);
      $('#roomChips').innerHTML = [...new Set(ctx.scope.map(s => s.loc))].sort(byRoom)
        .map(r => chip('rooms', r, r.replace(/^Building (\d+) - /, 'Bldg $1 \u00b7 '), rc[r] || 0)).join('');
      $('#lenChips').innerHTML = LENS.map(([k, l]) => chip('lens', k, l, lc[k] || 0)).join('');
    }
    function togglePanel() {
      state.panel = !state.panel;
      $('#panel').hidden = !state.panel;
      $('#layout').classList.toggle('with-panel', state.panel);
      refresh();
      if (state.panel && getComputedStyle($('#layout')).gridTemplateColumns.trim().split(/\s+/).length === 1) $('#panel').scrollIntoView({ block: 'nearest' });
    }
    // Re-rendering the panel replaces its buttons, so put keyboard focus back on the same control.
    function keepFocus(fn) {
      const a = document.activeElement, keys = ['data-cal', 'data-week', 'data-dow', 'data-facet', 'data-val', 'data-class', 'data-opt', 'data-reset'];
      const sel = a && a.closest && a.closest('#panel') ? keys.filter(k => a.hasAttribute(k)).map(k => '[' + k + '="' + CSS.escape(a.getAttribute(k)) + '"]').join('') : '';
      fn();
      if (sel) { const el = document.querySelector('#panel ' + sel); if (el && !el.disabled) el.focus(); }
    }

    /* ---------- role picker ---------- */
    let roleTarget = null;
    const TOPICS = DATA.topics || [], RT = DATA.rt || [];
    let roleTopic = null;
    // Roles in the same area whose class list is identical, so the user knows a near-miss pick costs nothing.
    const roleSig = (() => {
      const sets = ROLES.map(() => new Set());
      S.forEach(s => s.roles.forEach(i => sets[i].add(s.sc)));
      return sets.map(x => [...x].sort().join('\u0001'));
    })();
    const roleInfo = i => RT[i] || { t: [], f: '', sp: '', c: 0, p: '', k: '' };
    function openRole() {
      $('#rolePick').hidden = false; $('#roleConfirm').hidden = true; $('#roleFoot').hidden = isAll();
      $('#roleClose').hidden = state.role == null;
      const cont = $('#roleContinue');
      cont.hidden = state.role == null;
      if (isAll()) cont.innerHTML = '<span>You are viewing <strong>every session for every role</strong>. Pick your role below to see only your classes.</span><button type="button" class="btn" data-close>Keep showing all</button>';
      else if (state.role != null) cont.innerHTML = '<span>Current role: <strong>' + esc(state.role) + '</strong></span><button type="button" class="btn" data-close>Keep this role</button>';
      $('#roleAllBtn').textContent = 'Show all ' + ENTRIES.length + ' sessions';
      $('#roleSearch').value = '';
      showTopics();
      const dlg = $('#roleDlg'); showDlg(dlg);
      $('#roleSearch').focus();
    }
    function roleButton(i, opt) {
      opt = opt || {};
      const r = ROLES[i], x = roleInfo(i);
      const same = opt.same ? opt.same.filter(j => j !== i && roleSig[j] === roleSig[i]).map(j => ROLES[j]) : [];
      return '<button type="button" class="role-btn" data-pick="' + esc(r) + '"' + (r === state.role ? ' aria-current="true"' : '') + '>'
        + '<span class="role-main"><span>' + esc(r) + (x.c ? '<span class="role-badge">Most common</span>' : '') + '</span>'
        + (opt.topic ? '<span class="role-why">' + esc(TOPICS[x.t[0]].l) + (x.sp ? ' \u00b7 ' + esc(x.sp) : '') + '</span>' : '')
        + (opt.area ? '<span class="role-why"><strong>' + esc(opt.area) + '</strong></span>' : '')
        + (x.p ? '<span class="role-why">' + esc(x.p) + '</span>' : '')
        + (same.length ? '<span class="role-same">Same classes as: ' + esc(same.join(', ')) + '</span>' : '')
        + '</span><small>' + plural(roleCount[i], 'session') + '</small></button>';
    }
    function showTopics() {
      roleTopic = null;
      const two = TOPICS.length > 0;
      $('#roleStep').hidden = !two; $('#roleStep').textContent = 'Step 1 of 2';
      $('#roleTitle').textContent = two ? 'What area do you work in?' : 'Which role are you training for?';
      $('#roleLead').textContent = two
        ? 'Pick the area closest to your job. Next, you pick your exact EHRM role from a short list. Or search for your role by name.'
        : 'Pick your EHRM role to see only the classes offered to it.';
      $('#roleStep1').hidden = false; $('#roleStep2').hidden = true;
      const cur = state.role != null && !isAll() ? ROLES.indexOf(state.role) : -1;
      $('#topicGrid').innerHTML = TOPICS.map((t, ti) => {
        const n = RT.filter(x => x.t.includes(ti)).length;
        return '<button type="button" class="topic-btn" data-topic="' + ti + '"' + (cur >= 0 && roleInfo(cur).t[0] === ti ? ' aria-current="true"' : '') + '>'
          + '<strong>' + esc(t.l) + '</strong><span>' + esc(t.d) + '</span><small>' + plural(n, 'role') + '</small></button>';
      }).join('');
      renderRoles();
    }
    function showTopic(ti) {
      roleTopic = ti;
      const t = TOPICS[ti];
      $('#roleStep').hidden = false; $('#roleStep').textContent = 'Step 2 of 2';
      $('#roleTitle').textContent = 'Which EHRM role is yours?';
      $('#roleLead').textContent = 'Pick the role you were assigned. Roles marked Most common fit most staff in this area. Not sure? Ask your supervisor.';
      $('#roleStep1').hidden = true; $('#roleStep2').hidden = false;
      $('#topicTitle').textContent = t.l;
      const note = $('#topicNote'); note.hidden = !t.h; note.innerHTML = t.h || '';
      const members = ROLES.map((r, i) => i).filter(i => roleInfo(i).t.includes(ti));
      const groups = new Map();
      members.forEach(i => {
        const x = roleInfo(i), g = (t.g === 'f' ? x.f : x.sp) || 'Other roles';
        if (!groups.has(g)) groups.set(g, []);
        groups.get(g).push(i);
      });
      const byCommon = (a, b) => (roleInfo(b).c - roleInfo(a).c) || ROLES[a].localeCompare(ROLES[b]);
      const list = [...groups.entries()].map(([g, ids]) => [g, ids.sort(byCommon)])
        .sort((a, b) => (roleInfo(b[1][0]).c - roleInfo(a[1][0]).c) || (b[1].length - a[1].length) || a[0].localeCompare(b[0]));
      // One-role groups are usually niche jobs held by a handful of staff; list them last so broad roles are seen first.
      const RARE = 'Specialized roles \u2013 pick one only if it is exactly your job';
      const main = list.filter(([, ids]) => ids.length > 1 || roleInfo(ids[0]).c);
      const rare = list.filter(x => !main.includes(x)).map(([g, ids]) => [ids[0], g]).sort((a, b) => ROLES[a[0]].localeCompare(ROLES[b[0]]));
      $('#roleGroups').innerHTML = main.map(([g, ids]) => '<section class="role-group"><h4>' + esc(g) + '</h4><div class="role-list">'
        + ids.map(i => roleButton(i, { same: members })).join('') + '</div></section>').join('')
        + (rare.length ? '<section class="role-group"><h4>' + RARE + '</h4><div class="role-list">'
          + rare.map(([i, g]) => roleButton(i, { same: members, area: g })).join('') + '</div></section>' : '');
      $('#roleDlg .dlg-body').scrollTop = 0;
      $('#roleBack').focus();
    }
    function renderRoles() {
      const raw = $('#roleSearch').value, q = raw.trim().toLowerCase().split(/\s+/).filter(Boolean);
      const box = $('#roleHits'), two = TOPICS.length > 0;
      $('#topicGrid').hidden = two && q.length > 0;
      if (two && !q.length) { box.hidden = true; box.innerHTML = ''; return; }
      const text = i => { const x = roleInfo(i); return [ROLES[i], x.k, x.p, x.f, x.sp].concat(x.t.map(ti => TOPICS[ti].l)).join(' ').toLowerCase(); };
      const hits = ROLES.map((r, i) => i).filter(i => q.every(w => text(i).includes(w)))
        .sort((a, b) => (q.every(w => ROLES[b].toLowerCase().includes(w)) - q.every(w => ROLES[a].toLowerCase().includes(w))) || (roleInfo(b).c - roleInfo(a).c) || ROLES[a].localeCompare(ROLES[b]));
      box.hidden = false;
      box.innerHTML = hits.length
        ? (two ? '<p class="role-hits-head">' + plural(hits.length, 'role') + ' match &ldquo;' + esc(raw.trim()) + '&rdquo;</p>' : '')
          + '<div class="role-list">' + hits.map(i => roleButton(i, { topic: two })).join('') + '</div>'
        : '<p class="empty">No roles match &ldquo;' + esc(raw) + '&rdquo;.' + (two ? ' Clear the search and pick your area instead.' : '') + '</p>';
    }
    function pickRole(r) {
      if (r === state.role) { $('#roleDlg').close(); return; }
      if (state.pending.length) {
        roleTarget = r;
        $('#rolePick').hidden = true; $('#roleFoot').hidden = true;
        const c = $('#roleConfirm'); c.hidden = false;
        c.innerHTML = '<div class="notice notice-warn"><strong>' + (r === ALL ? 'Showing all sessions' : 'Changing your role') + ' will empty My Class List.</strong><br>'
          + 'You have ' + plural(state.pending.length, 'session') + ' in My Class List for <strong>' + esc(state.role) + '</strong>. You check out one role at a time.'
          + ' To keep them, check out first (press SUBMIT in the Training App), then come back.</div>'
          + '<div class="confirm-actions"><button type="button" class="btn" id="roleKeep">Keep ' + esc(state.role) + '</button>'
          + '<button type="button" class="btn btn-primary" id="roleSwitch">' + (r === ALL ? 'Show all sessions' : 'Change to ' + esc(r)) + ' and clear my list</button></div>';
        $('#roleKeep').focus();
        return;
      }
      setRole(r);
    }
    function setRole(r, opt) {
      opt = opt || {};
      const cleared = state.pending.length > 0;
      state.role = r; state.pending = [];
      if (opt.keep) pruneFilters(); else resetFilters();
      saveState(); refresh();
      if ($('#roleDlg').open) $('#roleDlg').close();
      if (!opt.quiet) toast((r === ALL ? 'Showing every session for every role.' : 'Showing classes for ' + r + '.') + (cleared ? ' My Class List was emptied.' : ''));
    }

    /* ---------- details popup ---------- */
    function openDetail(s) {
      const f = s.first, dlg = $('#detailDlg');
      dlg.dataset.key = f.key; renderDetail(f);
      showDlg(dlg);
      dlg.querySelector('.x').focus();
      dlg.querySelector('.dlg-body').scrollTop = 0;
    }
    const fact = (t, v) => '<div><dt>' + t + '</dt><dd>' + v + '</dd></div>';
    function renderDetail(s) {
      if (!s) return;
      s = s.first;
      const d = DESC[s.sc] || {}, multi = s.parts.length > 1, added = ctx.pendFirst.has(s.key);
      const needed = added ? 0 : s.parts.filter(x => !isPending(x)).length;
      const clash = clashes(s), dup = added ? [] : sameClassPending(s), rooms = [...new Set(s.parts.map(x => x.loc))];
      $('#detailTitle').textContent = s.cls;
      $('#detailSub').textContent = multi ? s.parts.length + '-day class \u00b7 ' + s.parts.map(x => fmtDate(x.d, true)).join(' and ')
        : fmtDate(s.d) + ' \u00b7 ' + tmText(s);
      let h = '<dl class="facts">';
      if (multi) s.parts.forEach(x => { h += fact('Day ' + x.day, esc(fmtDate(x.d, true)) + '<br>' + tm(x)); });
      else h += fact('Date', esc(fmtDate(s.d))) + fact('Time (Central)', tm(s));
      h += fact(multi ? 'Total class time' : 'Length', fmtLen(s.parts.reduce((t, x) => t + x.dur, 0)))
        + fact('Location', [...new Set(s.parts.map(x => x.where))].map(esc).join('<br>'))
        + fact(isAll() ? 'Offered to' : 'Your role', isAll() ? plural(s.roles.length, 'role') : esc(state.role))
        + '</dl>';
      if (added) h += '<div class="notice notice-ok">&#10003; ' + (multi ? 'All ' + s.parts.length + ' days of this class are' : 'This session is') + ' in My Class List.</div>';
      const virt = s.parts.find(x => x.virt);
      if (virt) h += '<div class="notice notice-info"><strong>Virtual class on Microsoft Teams.</strong> '
        + (virt.tl ? '<a href="' + esc(virt.tl) + '" target="_blank" rel="noopener">Join the Teams meeting</a> at class time. The link is also emailed to you.'
          : 'No classroom visit is needed. Your instructor will email you the Teams &ldquo;Join meeting&rdquo; link before class.') + '</div>';
      if (multi) h += '<div class="notice notice-info"><strong>One sign-up covers all ' + s.parts.length + ' days.</strong> You sign up through Day 1, and '
        + (s.parts.length === 2 ? 'Day 2 is' : 'Days 2&ndash;' + s.parts.length + ' are') + ' added to My Class List automatically (' + s.parts.length + ' of your ' + MAX_PENDING + ' spots). Plan to attend every day:<ul>'
        + s.parts.map(x => '<li><strong>Day ' + x.day + ':</strong> ' + esc(fmtDate(x.d)) + ', ' + tm(x) + (rooms.length > 1 ? ' (' + esc(x.loc) + ')' : '') + '</li>').join('') + '</ul></div>';
      if (clash.length) h += '<div class="notice notice-warn"><strong>Time conflict:</strong> this overlaps with '
        + clash.map(c => esc(c.cls) + (c.parts.length > 1 ? ' (Day ' + c.day + ')' : '') + ' on ' + esc(fmtDate(c.d, true)) + ', ' + tm(c)).join('; ') + ' in My Class List.</div>';
      if (dup.length) h += '<div class="notice notice-warn">You already have <strong>' + esc(s.cls) + '</strong> in My Class List for ' + esc(dup[0].parts.map(x => fmtDate(x.d, true)).join(' + ')) + '. You can switch to this date instead.</div>';
      h += '<section class="about"><h3>About this class</h3>';
      h += d.t ? d.t.split(/\n\n+/).map(p => '<p>' + esc(p) + '</p>').join('') : '<p class="soon">A full description for this class is coming soon.</p>';
      const track = [...new Set([d.track, d.svc].filter(Boolean))];
      if (track.length) h += '<p><strong>Track:</strong> ' + esc(track.join(' \u00b7 ')) + '</p>';
      if (d.wf && d.wf.length) h += '<details class="wf"' + (d.t ? '' : ' open') + '><summary>Workflows practiced (' + d.wf.length + ')</summary><ul>' + d.wf.map(w => '<li>' + esc(w) + '</li>').join('') + '</ul></details>';
      if (isAll() || s.roles.length > 1) h += '<details class="wf"><summary>' + (isAll() ? 'Roles this class is offered to' : 'Roles sharing this session') + ' (' + s.roles.length + ')</summary><ul>' + s.roles.map(i => '<li>' + esc(ROLES[i]) + '</li>').join('') + '</ul></details>';
      h += '</section>';
      const others = ctx.scope.filter(x => x.cls === s.cls && x !== s).sort(cmpDate);
      if (others.length) h += '<section class="other"><h3>Other dates for this class</h3><div class="other-list">'
        + others.map(x => '<button type="button" class="btn" data-id="' + x.id + '">' + esc(x.parts.map(p => fmtDate(p.d, true)).join(' + ')) + ', ' + esc(x.stx)
          + (x.virt !== s.virt ? ' &middot; ' + esc(x.loc) : '') + (ctx.pendFirst.has(x.key) ? ' &#10003;' : '') + '</button>').join('') + '</div></section>';
      $('#detailBody').innerHTML = h;

      let f;
      if (isAll()) {
        const names = s.roles.map(i => ROLES[i]).sort((a, b) => a.localeCompare(b));
        f = '<label class="role-inline">Your role <select id="addRole" autocomplete="off"><option value="">Choose your role&hellip;</option>'
          + names.map(r => '<option value="' + esc(r) + '">' + esc(r) + '</option>').join('') + '</select></label>'
          + '<button type="button" class="btn btn-primary" data-act="addAs" id="addAsBtn" disabled>Add to My Class List' + (multi ? ' (all ' + s.parts.length + ' days)' : '') + '</button>';
      } else if (added) {
        f = '<span class="note">' + (multi ? 'Removing it removes all ' + s.parts.length + ' days.' : '') + '</span>'
          + '<button type="button" class="btn btn-remove" data-act="remove">Remove from My Class List</button>'
          + '<button type="button" class="btn btn-primary" data-act="viewlist">View My Class List</button>';
      } else if (dup.length) {
        f = '<span class="note">My Class List keeps one date per class.</span><button type="button" class="btn" data-close>Close</button><button type="button" class="btn btn-primary" data-act="switch">Switch to this date</button>';
      } else if (state.pending.length + needed > MAX_PENDING) {
        f = '<span class="note">My Class List is full (' + state.pending.length + ' of ' + MAX_PENDING + (needed > 1 ? '; this class needs ' + needed + ' spots' : '') + '). Remove a class, or check out first.</span>'
          + '<button type="button" class="btn" data-act="viewlist">View My Class List</button>';
      } else {
        f = '<span class="note">' + (state.pending.length + needed) + ' of ' + MAX_PENDING + ' after adding</span><button type="button" class="btn" data-close>Close</button>'
          + '<button type="button" class="btn btn-primary" data-act="add">Add to My Class List' + (needed > 1 ? ' (all ' + needed + ' days)' : '') + '</button>';
      }
      $('#detailFoot').innerHTML = f;
    }

    /* ---------- My Class List popup (works like a shopping cart; checkout opens the Training App) ---------- */
    function openPending() { renderPending(); const dlg = $('#pendingDlg'); showDlg(dlg); dlg.querySelector('.x').focus(); }
    function renderPending() {
      const groups = pendingClasses(), count = state.pending.length;
      $('#pendingSub').innerHTML = hasRole()
        ? 'Role: <strong>' + esc(state.role) + '</strong> &middot; <button type="button" class="link" data-role-open>Change role</button>'
        : 'You choose your role when you add your first class.';
      let h;
      if (!groups.length) {
        h = '<div class="empty">My Class List is empty.<br>Open any class and choose <strong>Add to My Class List</strong>.</div>';
      } else {
        h = '<ul class="pend">' + groups.map(f => {
          const multi = f.parts.length > 1;
          return '<li><button type="button" class="open" data-id="' + f.id + '"><span class="what">' + esc(f.cls)
            + (multi ? '<span class="pill pill-multi">' + f.parts.length + '-day class</span>' : '')
            + (f.virt ? '<span class="pill pill-virtual">Virtual &middot; Teams</span>' : '') + '</span>'
            + f.parts.map(x => '<span class="when">' + (multi ? 'Day ' + x.day + ' &middot; ' : '') + esc(fmtDate(x.d, true)) + ' &middot; ' + tm(x) + '</span>').join('')
            + '<span class="where">' + [...new Set(f.parts.map(x => x.where))].map(esc).join(', ') + '</span></button>'
            + '<button type="button" class="btn btn-remove" data-remove="' + f.id + '" aria-label="Remove ' + esc(f.cls) + '">Remove</button></li>';
        }).join('') + '</ul>';
        const items = pendingSessions(), warn = [];
        items.forEach((a, i) => items.slice(i + 1).forEach(b => {
          if (a.first !== b.first && a.d === b.d && mins(a.st) < mins(b.et) && mins(b.st) < mins(a.et)) warn.push(esc(a.cls) + ' and ' + esc(b.cls) + ' overlap on ' + esc(fmtDate(a.d, true)) + '.');
        }));
        if (warn.length) h += '<div class="notice notice-warn" style="margin-top:12px"><strong>Please check:</strong><ul>' + warn.map(w => '<li>' + w + '</li>').join('') + '</ul></div>';
        h += '<details class="next"><summary>What happens at checkout?</summary><ol>'
          + '<li>The Training App opens in a new tab with these classes filled in, and this list empties.</li>'
          + '<li>The app checks that each class still has an open seat.</li>'
          + '<li>Accept the agreement, review your classes, and press <strong>SUBMIT</strong>. You are registered when the app shows its confirmation screen.</li></ol></details>';
      }
      $('#pendingBody').innerHTML = h;
      $('#pendingFoot').innerHTML = groups.length
        ? '<span class="cart-total">' + plural(count, 'session') + ' of ' + MAX_PENDING + '</span>'
        + '<button type="button" class="btn" data-close>Keep Browsing For More Classes</button>'
        + '<a class="btn btn-primary" id="submitBtn" href="' + esc(registrationUrl()) + '" target="_blank" rel="noopener" title="Opens the Training App in a new tab to finish checkout">Proceed to Checkout &#8599;</a>'
        : '<button type="button" class="btn btn-primary" data-close>Browse classes</button>';
    }
    // After checkout the Training App owns the request, so the page starts fresh (the role is kept).
    function checkedOut() {
      state.pending = []; resetFilters(); saveState(); refresh();
      ['pendingDlg', 'detailDlg'].forEach(id => { const d = document.getElementById(id); if (d.open) d.close(); });
      window.scrollTo(0, 0);
      toast('The Training App opened in a new tab. Press SUBMIT there to finish.');
    }

    /* ---------- page chrome ---------- */
    // Popups can stack (for example, a class opened from the pending list), so Escape closes only the top one.
    const dlgStack = [];
    function showDlg(dlg) { if (!dlg.open) { dlg.showModal(); dlgStack.push(dlg); } }
    function applyView() {
      document.body.classList.toggle('phone', state.phone);
      const b = $('#viewBtn');
      $('#viewLabel').textContent = state.phone ? 'Full-width view' : 'Phone view';
      b.title = state.phone ? 'Switch back to the full-width view' : 'Preview this page at phone size';
      b.setAttribute('aria-label', b.title);
      // Dark mode is never saved, so every visit starts in the light theme like the rest of the page.
      document.body.classList.toggle('dark', state.dark);
      const tb = $('#themeBtn');
      $('#themeLabel').textContent = state.dark ? 'Light mode' : 'Dark mode';
      tb.title = state.dark ? 'Switch back to the light theme' : 'Switch to a dark theme';
      tb.setAttribute('aria-pressed', String(state.dark));
      setAppbarHeight();
    }
    function setAppbarHeight() { document.documentElement.style.setProperty('--appbar-h', $('#appbar').offsetHeight + 'px'); }
    function renderFooter() {
      const classes = new Set(ENTRIES.map(s => s.cls)).size;
      $('#footStats').textContent = 'Schedule updated ' + META.updated + ' \u00b7 ' + plural(ENTRIES.length, 'class session') + ' \u00b7 '
        + plural(classes, 'class', 'classes') + ' \u00b7 ' + plural(ROLES.length, 'role') + ' \u00b7 Page ' + APP.version + ', built ' + META.built;
      $('#footApp').href = $('#activeBtn').href = APP.base + '?tenantId=' + APP.tenantId;
    }

    /* ---------- events ---------- */
    document.addEventListener('click', e => {
      const t = e.target.closest('button,a'); if (!t) return;
      const dlg = t.closest('dialog');
      if (t.hasAttribute('data-close')) { if (dlg) dlg.close(); return; }
      if (t.hasAttribute('data-role-open')) { openRole(); return; }
      if (t.hasAttribute('data-clear') || t.id === 'clearFilters') { resetFilters(); refresh(); return; }
      if (t.dataset.pick != null) { pickRole(t.dataset.pick); return; }
      if (t.dataset.topic != null) { showTopic(+t.dataset.topic); return; }
      if (t.id === 'roleBack') { showTopics(); $('#roleSearch').focus(); return; }
      if (t.id === 'roleKeep') { openRole(); return; }
      if (t.id === 'roleSwitch') { setRole(roleTarget); return; }
      if (t.dataset.remove != null) { removeSession(S[+t.dataset.remove]); return; }
      if (t.dataset.id != null) { openDetail(S[+t.dataset.id]); return; }
      if (t.id === 'submitBtn') { setTimeout(checkedOut, 0); return; }
      if (t.id === 'moreBtn' || t.id === 'panelClose') { togglePanel(); return; }
      if (t.id === 'panelReset') { resetPanelFilters(); refresh(); return; }
      if (t.id === 'viewBtn') { state.phone = !state.phone; saveState(); applyView(); return; }
      if (t.id === 'themeBtn') { state.dark = !state.dark; applyView(); return; }
      if (t.dataset.reset) { keepFocus(() => { resetFacet(t.dataset.reset); refresh(); }); return; }
      if (t.dataset.cal) { keepFocus(() => { toggleIn(state.dates, t.dataset.cal); refresh(); }); return; }
      if (t.dataset.week != null) {
        keepFocus(() => {
          const ds = t.dataset.week.split(',').filter(Boolean), on = ds.every(d => state.dates.has(d));
          ds.forEach(d => { if (on) state.dates.delete(d); else state.dates.add(d); }); refresh();
        });
        return;
      }
      if (t.dataset.dow != null) { keepFocus(() => { toggleIn(state.dows, +t.dataset.dow); refresh(); }); return; }
      if (t.dataset.facet) { keepFocus(() => { toggleIn(state[t.dataset.facet], t.dataset.val); refresh(); }); return; }
      if (t.dataset.unset) { unset(t.dataset.unset, t.dataset.val); refresh(); return; }
      const act = t.dataset.act;
      if (!act) return;
      const s = byKey[$('#detailDlg').dataset.key];
      const added = () => { $('#detailDlg').close(); openPending(); };
      if (act === 'add') { if (addSession(s)) added(); }
      else if (act === 'addAs') { const r = $('#addRole').value; if (!r) return; setRole(r, { keep: true, quiet: true }); if (addSession(s, 'Your role is now ' + r + '. ')) added(); }
      else if (act === 'remove') removeSession(s);
      else if (act === 'switch') switchTo(s);
      else if (act === 'viewlist') { $('#detailDlg').close(); openPending(); }
    });
    document.addEventListener('change', e => {
      const t = e.target;
      if (t.dataset.class != null) { keepFocus(() => { toggleIn(state.classes, t.dataset.class); refresh(); }); return; }
      if (t.dataset.opt) { keepFocus(() => { state[t.dataset.opt] = t.checked; refresh(); }); return; }
      if (t.id === 'addRole') $('#addAsBtn').disabled = !t.value;
    });
    ['detailDlg', 'pendingDlg', 'roleDlg'].forEach(id => {
      const dlg = document.getElementById(id);
      dlg.addEventListener('click', e => { if (e.target === dlg && (id !== 'roleDlg' || state.role != null)) dlg.close(); });
      dlg.addEventListener('close', () => { const i = dlgStack.indexOf(dlg); if (i >= 0) dlgStack.splice(i, 1); });
    });
    document.addEventListener('keydown', e => {
      if (e.key !== 'Escape' || !dlgStack.length) return;
      e.preventDefault();
      const top = dlgStack[dlgStack.length - 1];
      if (top.id !== 'roleDlg' || state.role != null) top.close();
    }, true);
    $('#roleDlg').addEventListener('cancel', e => { if (state.role == null) e.preventDefault(); });
    $('#roleClose').addEventListener('click', () => $('#roleDlg').close());
    $('#roleSearch').addEventListener('input', renderRoles);
    $('#roleSearch').addEventListener('keydown', e => { if (e.key === 'Enter') { const b = $('#roleHits .role-btn'); if (b) { e.preventDefault(); b.click(); } } });
    $('#roleChip').addEventListener('click', openRole);
    $('#pendingBtn').addEventListener('click', openPending);
    $('#fClass').addEventListener('change', e => { const v = e.target.value; if (v === '__multi') return; state.classes.clear(); if (v) state.classes.add(v); refresh(); });
    $('#fLoc').addEventListener('change', e => { keepFocus(() => { state.loc = e.target.value; refresh(); }); });
    $('#fSort').addEventListener('change', e => { state.sort = e.target.value; refresh(); });
    $('#classSearch').addEventListener('input', () => { if (ctx) renderClassList(); });
    window.addEventListener('resize', setAppbarHeight);
    if ('IntersectionObserver' in window) {
      new IntersectionObserver(es => { $('#appbar').classList.toggle('scrolled', !es[0].isIntersecting); }, { rootMargin: '-80px 0px 0px 0px' }).observe($('#hero'));
    }

    /* ---------- start ---------- */
    (function init() {
      const md = iso => { const d = pd(iso); return MONTHS[d.getMonth()].slice(0, 3) + ' ' + d.getDate(); };
      $('#heroSub').textContent = 'Edward Hines Jr. VA Hospital \u00b7 ' + md(META.first) + ' \u2013 ' + md(META.last) + ', ' + META.last.slice(0, 4);
      purgeSaved();
      if ('scrollRestoration' in history) history.scrollRestoration = 'manual';
      if (location.search || location.hash) history.replaceState(null, '', location.pathname);
      resetControls(); window.scrollTo(0, 0);
      loadState(); applyView(); renderFooter(); refresh();
      if (state.role == null) openRole();
    })();
    // Back/Forward can show a frozen copy of the page from the browser's memory; reload it so it starts fresh.
    window.addEventListener('pageshow', e => { if (e.persisted) location.reload(); });
  </script>
</body>

</html>"""

if __name__ == "__main__":
    main()

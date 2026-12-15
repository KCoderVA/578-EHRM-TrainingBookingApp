#   Copyright 2026-12-10 Coder, Kyle J. (github.com/KCoderVA)
#
#   Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License. You may obtain a copy of the License at
#
#       http://www.apache.org/licenses/LICENSE-2.0
#
#   Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the License for the specific language governing permissions and limitations under the License.
"""Build the self-contained Learning Lab class-registration page (docs/index.html).

Reads the role-by-session schedule export (User_MasterScheduleList CSV), fills in class
descriptions from the MasterScheduleList export and the national EHRM Scenario list, embeds the
page images from assets/images/learningLabExplorer/, and writes a single HTML file with
everything inside it. Rerun it whenever the schedule CSV changes.

Usage (from anywhere inside the repo):
    python buildLearningLabExplorer.py
    python buildLearningLabExplorer.py --schedule <csv> --out <html> --copy-to <html>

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

EXPLORER_VERSION = "v7.1"

DEFAULT_SCHEDULE = r"src\sharePoint\list\users_MasterScheduleList\2026.12.11_User_MasterScheduleList.csv"
DEFAULT_MASTER = r"src\sharePoint\list\masterScheduleList\local\2026.12.08_MasterScheduleList.csv"
DEFAULT_SCENARIOS = r"src\sharePoint\list\nationalEHRM\sandbox\ehrmScenarios\local\Scenario.csv"
DEFAULT_IMAGES = r"assets\images\learningLabExplorer"
DEFAULT_OUT = r"docs\index.html"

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
    for Day 1; adding it puts every day of its run on the pending list. A class repeated on several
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
                "dur": int((end - start).total_seconds() // 60),
                "bn": bn, "bnum": bnum, "rn": rn, "rnum": rnum, "fl": fl, "loc": loc,
                "virt": 1 if bnum in ("888", "999") else 0,
                "cap": int(float(r["RoomCapacityMax_number"] or 0)),
                "qty": int(float(r["RoleQTY_number"] or 0)),
                "dt": r["TrainingCombinedDateTime_text"].strip(),
                "roles": set(),
            }
        g["roles"].add(role_idx[r["RoleName_text"].strip()])

    sessions = sorted(groups.values(), key=lambda s: (s["d"], s["st"], s["sc"].lower(), s["loc"]))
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
    args = ap.parse_args()

    root = find_repo_root(Path(__file__).resolve().parent)

    def resolve(value: str | None, default: str) -> Path:
        return Path(value) if value else root / default

    schedule = resolve(args.schedule, DEFAULT_SCHEDULE)
    if not schedule.is_file():
        sys.exit(f"Schedule CSV not found: {schedule}")
    master, scenarios = resolve(args.master, DEFAULT_MASTER), resolve(args.scenarios, DEFAULT_SCENARIOS)
    for label, p in (("MasterScheduleList", master), ("Scenario", scenarios)):
        if not p.is_file():
            print(f"NOTE: {label} CSV not found ({p}); skipping that description source.")

    html = render_html(build_data(schedule, master, scenarios), load_images(resolve(args.images, DEFAULT_IMAGES)))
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
<title>Learning Lab Class Registration | Edward Hines Jr. VA Hospital</title>
<link rel="icon" type="image/png" href="__IMG_ICON__">
<style>
:root{
  --navy:#112e51; --night:#000b26; --night-2:#071a42; --blue:#0071bb; --blue-d:#205493; --blue-l:#e7f2fa;
  --gold:#fdb81e; --bg:#f1f3f6; --card:#fff; --ink:#1b1b1b; --muted:#5b616b; --line:#d6dbe1;
  --ok:#2e8540; --ok-l:#e7f4e4; --warn:#8a4b00; --warn-l:#fff4e0; --danger:#b50909; --focus:#fdb81e; --multi:#5c3c92;
  --radius:10px; --shadow:0 1px 3px rgba(17,46,81,.12); --appbar-h:64px;
}
*{box-sizing:border-box}
[hidden]{display:none!important}
html{scroll-padding-top:calc(var(--appbar-h) + 12px)}
body{margin:0;font-family:"Segoe UI",system-ui,-apple-system,Roboto,Arial,sans-serif;background:var(--bg);color:var(--ink);line-height:1.45;font-size:16px}
button,input,select,a{font:inherit}
img{max-width:100%}
:focus-visible{outline:3px solid var(--focus);outline-offset:2px}
.sr-only{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0 0 0 0);white-space:nowrap}
.skip{position:absolute;left:-999px;top:8px;background:#fff;color:var(--navy);padding:8px 12px;z-index:30;border-radius:6px}
.skip:focus{left:8px}
.page{container:page/inline-size;min-height:100vh;background:var(--bg)}
.wrap{padding-left:24px;padding-right:24px}
.muted{color:var(--muted)}

/* phone-sized view (toggle in the app bar) */
body.phone{background:#c5ced9}
body.phone .page{max-width:430px;margin:0 auto;box-shadow:0 0 0 1px #98a4b3,0 14px 44px rgba(0,0,0,.3)}
body.phone dialog{width:min(420px,calc(100vw - 24px))}

/* brand bar */
.brandbar{background:#fff;border-bottom:1px solid var(--line)}
.brandbar-in{display:flex;align-items:center;justify-content:space-between;gap:10px 20px;flex-wrap:wrap;padding-top:8px;padding-bottom:8px}
.va-logo{display:block;height:46px;width:auto}
.brand-links{display:flex;gap:6px 20px;flex-wrap:wrap;font-size:.92rem}
.brand-links a{color:var(--blue-d);font-weight:600;text-decoration:none}
.brand-links a:hover{text-decoration:underline}

/* app bar */
.appbar{background:var(--night);color:#fff;position:sticky;top:0;z-index:6;border-bottom:1px solid rgba(255,255,255,.1)}
.appbar.scrolled{box-shadow:0 3px 12px rgba(0,0,0,.35)}
.appbar-in{display:flex;align-items:center;gap:8px 16px;flex-wrap:wrap;padding-top:10px;padding-bottom:10px}
.appbar-title{flex:1 1 280px;min-width:0;opacity:0;visibility:hidden;transition:opacity .2s}
.appbar.scrolled .appbar-title{opacity:1;visibility:visible}
.appbar-title strong{display:block;font-size:1.05rem;line-height:1.2}
.appbar-title span{font-size:.82rem;opacity:.8}
.appbar-actions{display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-left:auto}
.role-chip{max-width:360px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;display:inline-block}
.ico{flex:none}
body.phone .ico-phone,body:not(.phone) .ico-desk{display:none}

/* buttons */
.btn{display:inline-flex;align-items:center;justify-content:center;gap:6px;border:1px solid var(--line);border-radius:8px;padding:9px 16px;cursor:pointer;font-weight:600;background:#fff;color:var(--blue-d);text-decoration:none;line-height:1.2}
.btn:hover{background:var(--blue-l)}
.btn:disabled{opacity:.55;cursor:not-allowed}
.btn-primary{background:var(--blue);border-color:var(--blue);color:#fff}
.btn-primary:hover{background:var(--blue-d)}
.btn-on-dark{background:transparent;color:#fff;border-color:rgba(255,255,255,.55)}
.btn-on-dark:hover{background:rgba(255,255,255,.12)}
.btn-remove{color:var(--danger);border-color:#e7b4b4}
.btn-remove:hover{background:#fbeaea}
.link{background:none;border:0;padding:0;color:var(--blue-d);text-decoration:underline;cursor:pointer;font-weight:600}
.count{display:inline-block;min-width:1.7em;padding:1px 7px;border-radius:999px;background:var(--focus);color:#000;font-size:.8rem;text-align:center;font-weight:700}

/* hero */
.hero{background:linear-gradient(100deg,var(--night-2) 0%,var(--night) 55%);color:#fff;border-bottom:4px solid var(--gold);overflow:hidden}
.hero-in{display:grid;grid-template-columns:minmax(0,1fr) auto;gap:8px 32px;align-items:end;padding-top:20px}
.hero-text{padding-bottom:22px;min-width:0}
.eyebrow{margin:0;color:var(--gold);font-weight:700;letter-spacing:.14em;text-transform:uppercase;font-size:.78rem}
.hero h1{margin:4px 0 2px;font-size:clamp(1.55rem,2.5cqi,2.4rem);line-height:1.15}
.hero-sub{margin:0 0 14px;color:#d5deea}
.steps{display:flex;flex-wrap:wrap;gap:8px 24px;margin:0 0 16px;padding:0;list-style:none;counter-reset:step;font-size:.95rem;color:#dbe4f0}
.steps li::before{content:counter(step);counter-increment:step;display:inline-grid;place-items:center;width:1.55em;height:1.55em;margin-right:7px;border-radius:50%;background:var(--gold);color:var(--night);font-size:.8rem;font-weight:800}
.stats{display:flex;flex-wrap:wrap;gap:10px}
.stat{background:rgba(255,255,255,.08);border:1px solid rgba(255,255,255,.16);border-radius:10px;padding:8px 14px;min-width:120px}
.stat b{display:block;font-size:1.45rem;line-height:1.1}
.stat span{font-size:.72rem;text-transform:uppercase;letter-spacing:.06em;color:#c9d3e0}
.hero-art{display:block;height:240px;width:auto}

/* quick filters */
main{padding-bottom:36px}
.filters{margin-top:18px;background:var(--card);border:1px solid var(--line);border-radius:var(--radius);box-shadow:var(--shadow);padding:12px;display:grid;grid-template-columns:minmax(220px,2.4fr) repeat(4,minmax(140px,1fr)) auto;gap:10px;align-items:end}
.field label{display:block;font-size:.78rem;font-weight:700;color:var(--muted);text-transform:uppercase;letter-spacing:.4px;margin-bottom:3px}
.field input,.field select{width:100%;padding:8px 10px;border:1px solid #aeb5bf;border-radius:7px;background:#fff;color:var(--ink);height:40px}
.more-btn{height:40px;white-space:nowrap}
.more-btn[aria-expanded="true"]{background:var(--blue-l);border-color:#9cbfdc}
.active-filters{display:flex;flex-wrap:wrap;gap:6px;align-items:center;margin:10px 2px 0}
.active-filters[hidden]{display:none}
.af-label{font-size:.78rem;font-weight:700;color:var(--muted);text-transform:uppercase;letter-spacing:.4px;margin-right:2px}
.af-chip{border:1px solid #9cbfdc;background:var(--blue-l);color:var(--blue-d);border-radius:999px;padding:3px 10px;font-size:.85rem;cursor:pointer;font-weight:600}
.af-chip:hover{background:#d4e8f7}

/* layout: results + collapsible filter panel */
.layout{display:grid;grid-template-columns:minmax(0,1fr);gap:20px;align-items:start}
.layout.with-panel{grid-template-columns:minmax(0,1fr) 340px}
.result-bar{display:flex;justify-content:space-between;align-items:center;gap:10px;margin:14px 2px 2px;color:var(--muted);font-size:.92rem;flex-wrap:wrap}
.result-bar strong{color:var(--ink)}
.result-note{color:var(--muted);font-size:.85rem;margin:18px 2px 0}

/* week board (date sort): one row per week, one column per weekday */
.results-col{container:results/inline-size;min-width:0}
.week{margin-top:14px}
.week-head{font-size:.78rem;text-transform:uppercase;letter-spacing:.08em;color:var(--muted);margin:0 2px 6px;font-weight:700}
.week-grid{display:grid;grid-template-columns:repeat(var(--cols),minmax(0,1fr));gap:8px}
.day{background:#e6ebf1;border-radius:10px;padding:6px 6px 8px;min-width:0;display:flex;flex-direction:column;gap:6px}
.day.none{background:#edf0f4}
.day-head{margin:0;padding:3px 6px 1px;font-size:.92rem;color:var(--navy);display:flex;justify-content:space-between;align-items:baseline;gap:6px;flex-wrap:wrap}
.day-head small{font-weight:400;color:var(--muted);font-size:.78rem}
.d-long{display:none}
.day-empty{margin:0;padding:6px;color:#8a919b;font-size:.85rem;font-style:italic}
.day-list{display:grid;gap:6px}
.day .sess{padding:9px 11px 10px;box-shadow:none}
.list{display:grid;grid-template-columns:repeat(auto-fill,minmax(310px,1fr));gap:10px;margin-top:14px}

/* session cards */
.sess{display:flex;flex-direction:column;gap:3px;width:100%;text-align:left;background:var(--card);border:1px solid var(--line);border-left:5px solid var(--blue);border-radius:var(--radius);padding:11px 14px 12px;cursor:pointer;color:inherit;box-shadow:var(--shadow);transition:border-color .15s,box-shadow .15s,transform .15s}
.sess > span{display:block}
.sess > .sess-when,.sess > .sess-tags{display:flex}
.sess:hover{border-color:#9cbfdc;border-left-color:var(--blue-d);box-shadow:0 4px 14px rgba(17,46,81,.14);transform:translateY(-1px)}
.sess.multi{border-left-color:var(--multi)}
.sess.added{border-left-color:var(--ok);background:#fbfefb}
.sess.cont{background:#f6f8fa;border-style:dashed;border-left-style:solid;border-left-color:#9aa5b1;box-shadow:none}
.sess.cont.added{border-left-color:var(--ok)}
.sess-when{justify-content:space-between;align-items:baseline;gap:2px 8px;flex-wrap:wrap}
.sess-time{font-weight:700;color:var(--navy);font-size:.93rem}
.sess-len{color:var(--muted);font-size:.82rem;white-space:nowrap}
.sess-name{font-weight:700;font-size:1.02rem;line-height:1.3}
.sess-meta{color:var(--muted);font-size:.88rem}
.sess-days{font-size:.85rem;color:#3d2a63;background:#f1ecf8;border-radius:6px;padding:4px 8px;margin-top:3px}
.sess.cont .sess-days{background:none;padding:0;color:var(--muted)}
.sess-tags{flex-wrap:wrap;gap:5px;margin-top:5px}
.pill{display:inline-block;padding:2px 9px;border-radius:999px;font-size:.76rem;font-weight:700;white-space:nowrap}
.pill-ok{background:var(--ok-l);color:var(--ok)}
.pill-multi{background:#ece4f8;color:var(--multi)}
.pill-virtual{background:var(--blue-l);color:var(--blue-d)}
.pill-warn{background:var(--warn-l);color:var(--warn)}
.pill-roles{background:#eceef1;color:#3d4551}
.empty{background:var(--card);border:1px dashed #aeb5bf;border-radius:var(--radius);padding:28px;text-align:center;color:var(--muted);margin-top:14px}

/* filter panel */
.panel{background:var(--card);border:1px solid var(--line);border-radius:var(--radius);box-shadow:var(--shadow);position:sticky;top:calc(var(--appbar-h) + 12px);max-height:calc(100vh - var(--appbar-h) - 24px);overflow:auto;margin-top:14px}
.panel[hidden]{display:none}
.panel-head{display:flex;justify-content:space-between;align-items:center;gap:10px;padding:12px 14px;border-bottom:1px solid var(--line);position:sticky;top:0;background:#fff;z-index:1}
.panel-head h2{margin:0;font-size:1.02rem;color:var(--navy)}
.panel-head div{display:flex;align-items:center;gap:10px}
.psec{padding:12px 14px;border-bottom:1px solid var(--line)}
.psec:last-child{border-bottom:0}
.psec h3{margin:0 0 8px;font-size:.78rem;text-transform:uppercase;letter-spacing:.06em;color:var(--muted);display:flex;justify-content:space-between;align-items:center;gap:8px}
.psec h3 .link,.psec h3 small{font-size:.8rem;text-transform:none;letter-spacing:0}
.hint{font-size:.8rem;color:var(--muted);margin:8px 0 0}
.cal{display:grid;grid-template-columns:54px repeat(var(--cols),minmax(0,1fr));gap:4px;align-items:center}
.cal-dow,.cal-week{border:1px solid transparent;background:none;font-size:.74rem;font-weight:700;border-radius:6px;cursor:pointer;padding:3px 2px}
.cal-dow{color:var(--muted);text-transform:uppercase;text-align:center}
.cal-week{color:var(--blue-d);text-align:left;padding-left:4px;white-space:nowrap}
.cal-dow:hover,.cal-week:hover:not(:disabled){background:var(--blue-l)}
.cal-dow[aria-pressed="true"],.cal-week[aria-pressed="true"]{background:var(--navy);color:#fff}
.cal-week:disabled{color:#b6bcc5;cursor:default}
.cal-day{aspect-ratio:1/1;border:1px solid var(--line);border-radius:8px;background:#fff;display:flex;flex-direction:column;align-items:center;justify-content:center;font-size:.88rem;padding:0;cursor:pointer;color:var(--ink);line-height:1.05}
.cal-day b{font-weight:700}
.cal-day small{font-size:.66rem;color:var(--muted);min-height:.85em}
.cal-day.lv1{background:#eaf3fc}.cal-day.lv2{background:#cfe3f6}.cal-day.lv3{background:#a9cdef}
.cal-day:hover:not(:disabled){border-color:var(--blue)}
.cal-day.sel{background:var(--navy);border-color:var(--navy);color:#fff}
.cal-day.sel small{color:#dbe4f0}
.cal-day:disabled{opacity:.45;cursor:default}
.cal-day.off{border-color:transparent;background:none;color:#b6bcc5;cursor:default}
.chips{display:flex;flex-wrap:wrap;gap:6px}
.chip{border:1px solid var(--line);background:#fff;border-radius:999px;padding:4px 11px;font-size:.86rem;cursor:pointer;color:var(--ink)}
.chip small{color:var(--muted);margin-left:5px}
.chip:hover:not(:disabled){border-color:var(--blue);background:var(--blue-l)}
.chip[aria-pressed="true"]{background:var(--navy);border-color:var(--navy);color:#fff}
.chip[aria-pressed="true"] small{color:#dbe4f0}
.chip:disabled{opacity:.5;cursor:default}
.class-search{width:100%;padding:7px 10px;border:1px solid #aeb5bf;border-radius:7px;margin-bottom:8px}
.checklist{max-height:250px;overflow:auto;border:1px solid var(--line);border-radius:8px}
.check{display:flex;gap:8px;align-items:flex-start;padding:6px 10px;border-bottom:1px solid #eef0f3;font-size:.9rem;cursor:pointer}
.check:last-child{border-bottom:0}
.check:hover{background:var(--blue-l)}
.check input{margin-top:3px;accent-color:var(--navy);flex:none}
.check small{margin-left:auto;color:var(--muted);padding-left:6px}
.check.zero{color:#8a919b}
.opts .check{border:0;padding:5px 0}
.opts .check:hover{background:none}

/* dialogs */
dialog{border:0;padding:0;border-radius:14px;width:min(700px,calc(100vw - 24px));max-height:calc(100vh - 24px);box-shadow:0 18px 50px rgba(0,0,0,.35);color:var(--ink)}
dialog::backdrop{background:rgba(0,11,38,.6)}
.dlg{container:dlg/inline-size;display:flex;flex-direction:column;max-height:calc(100vh - 24px)}
.dlg-head{padding:18px 22px 12px;border-bottom:1px solid var(--line);display:flex;gap:12px;align-items:flex-start;border-top:5px solid var(--gold);border-radius:14px 14px 0 0}
.dlg-head > div{flex:1;min-width:0}
.dlg-head h2{margin:0;font-size:1.25rem;color:var(--navy)}
.dlg-head p{margin:4px 0 0;color:var(--muted);font-size:.92rem}
.x{border:0;background:none;font-size:1.6rem;line-height:1;cursor:pointer;color:var(--muted);padding:2px 6px;border-radius:6px}
.x:hover{background:var(--bg)}
.dlg-body{padding:16px 22px;overflow:auto}
.dlg-foot{padding:12px 22px;border-top:1px solid var(--line);display:flex;gap:10px;justify-content:flex-end;align-items:center;flex-wrap:wrap;background:#fafbfc;border-radius:0 0 14px 14px}
.dlg-foot .note{margin-right:auto;color:var(--muted);font-size:.88rem}
.dlg-foot[hidden],.dlg-body[hidden]{display:none}

/* role picker */
.role-search{width:100%;padding:10px 12px;border:1px solid #aeb5bf;border-radius:8px;margin-bottom:10px}
.role-list{display:grid;gap:6px;max-height:min(48vh,440px);overflow:auto;padding:2px}
.role-btn{display:flex;justify-content:space-between;gap:10px;width:100%;text-align:left;padding:10px 12px;border:1px solid var(--line);border-radius:8px;background:#fff;cursor:pointer;color:inherit}
.role-btn:hover{background:var(--blue-l);border-color:#9cbfdc}
.role-btn[aria-current="true"]{border-color:var(--blue);background:var(--blue-l);font-weight:700}
.role-btn small{color:var(--muted);white-space:nowrap}
.continue{display:flex;align-items:center;justify-content:space-between;gap:10px;flex-wrap:wrap;background:var(--blue-l);border:1px solid #9cbfdc;border-radius:8px;padding:10px 12px;margin-bottom:12px}
.continue[hidden]{display:none}
.confirm-actions{display:flex;gap:10px;justify-content:flex-end;flex-wrap:wrap;margin-top:14px}

/* details */
.facts{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:10px;margin:0 0 14px}
.facts div{background:var(--bg);border-radius:8px;padding:8px 12px}
.facts dt{font-size:.75rem;font-weight:700;color:var(--muted);text-transform:uppercase;letter-spacing:.4px}
.facts dd{margin:2px 0 0;font-weight:600}
.notice{border-radius:8px;padding:10px 12px;margin:0 0 12px;font-size:.93rem}
.notice-info{background:#f1ecf8;border:1px solid #cbb8e6}
.notice-warn{background:var(--warn-l);border:1px solid #f0c27b;color:#4a2d00}
.notice-ok{background:var(--ok-l);border:1px solid #9fd29a}
.notice ul{margin:6px 0 0;padding-left:20px}
.about h3,.other h3{font-size:1rem;margin:14px 0 6px;color:var(--navy)}
.about p{margin:0 0 10px}
.about .soon{color:var(--muted);font-style:italic}
details.wf{margin-top:8px;border:1px solid var(--line);border-radius:8px;padding:8px 12px}
details.wf summary{cursor:pointer;font-weight:600;color:var(--blue-d)}
details.wf ul{margin:8px 0 2px;padding-left:20px;columns:2 240px}
.other-list{display:flex;flex-wrap:wrap;gap:6px}
.other-list .btn{padding:6px 10px;font-size:.88rem}
.role-inline{display:flex;align-items:center;gap:8px;margin-right:auto;font-weight:600;font-size:.9rem;flex-wrap:wrap}
.role-inline select{padding:8px;border:1px solid #aeb5bf;border-radius:7px;max-width:280px;font-weight:400}

/* pending list */
.pend{list-style:none;margin:0;padding:0;display:grid;gap:8px}
.pend li{display:grid;grid-template-columns:1fr auto;gap:8px;align-items:center;border:1px solid var(--line);border-left:5px solid var(--ok);border-radius:8px;padding:10px 12px}
.pend .what{font-weight:700}
.pend .what .pill{margin-left:6px;vertical-align:1px}
.pend .when{font-weight:600;color:var(--navy);font-size:.9rem}
.pend .where{color:var(--muted);font-size:.88rem}
.pend .open{background:none;border:0;padding:0;text-align:left;cursor:pointer;color:inherit}
.pend .open > span{display:block}
.pend .open:hover .what{text-decoration:underline}
.next{margin-top:14px;font-size:.92rem;color:#333}
.next ol{margin:6px 0 0;padding-left:20px}

/* footer */
.site-footer{background:var(--night);color:#c9d3e0;border-top:4px solid var(--gold);font-size:.92rem;margin-top:12px}
.foot-grid{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:28px;padding-top:28px;padding-bottom:22px}
.site-footer h2{color:#fff;font-size:1.02rem;margin:0 0 10px}
.site-footer p{margin:0 0 10px}
.site-footer ul,.site-footer ol{margin:0;padding-left:18px;display:grid;gap:7px}
.site-footer ul.plain{list-style:none;padding-left:0}
.site-footer a{color:#8fd3ff}
.site-footer a:hover{color:#fff}
.fl{display:block;font-size:.75rem;text-transform:uppercase;letter-spacing:.06em;color:#9fb0c5}
.foot-btn{display:inline-flex;align-items:center;gap:6px;margin-top:12px;background:var(--gold);color:var(--night)!important;font-weight:700;border-radius:8px;padding:9px 14px;text-decoration:none}
.foot-btn:hover{filter:brightness(1.06)}
.team-logo{display:block;width:230px;height:auto;margin:2px 0 12px}
.fine{font-size:.82rem;color:#9fb0c5}
.foot-bottom{border-top:1px solid rgba(255,255,255,.12);padding-top:14px;padding-bottom:18px;display:flex;flex-wrap:wrap;gap:8px 28px;justify-content:space-between;font-size:.8rem;color:#9fb0c5}

/* toast */
.toast{position:fixed;left:50%;bottom:22px;transform:translateX(-50%) translateY(30px);opacity:0;background:#1b1b1b;color:#fff;padding:10px 16px;border-radius:8px;box-shadow:0 6px 20px rgba(0,0,0,.3);transition:.25s;z-index:50;max-width:calc(100vw - 32px);pointer-events:none}
.toast.show{opacity:1;transform:translateX(-50%) translateY(0)}

/* responsive (container queries also drive the phone-sized view) */
@container page (max-width:1180px){
  .foot-grid{grid-template-columns:repeat(2,minmax(0,1fr))}
}
@container page (max-width:1000px){
  .layout.with-panel{grid-template-columns:minmax(0,1fr)}
  .panel{position:static;max-height:none;order:-1}
  .filters{grid-template-columns:repeat(3,minmax(0,1fr))}
  .filters .field-search{grid-column:1/-1}
  .more-btn{grid-column:auto}
}
@container page (max-width:760px){
  .hero-art{height:180px}
}
@container page (max-width:640px){
  .wrap{padding-left:14px;padding-right:14px}
  .va-logo{height:38px}
  .appbar-title{display:none}
  .appbar-actions{width:100%;margin-left:0}
  .appbar-actions .btn{flex:1 1 auto}
  .hero{background:var(--night)}
  .hero-in{grid-template-columns:minmax(0,1fr)}
  .hero-text{padding-bottom:6px}
  .hero-art{height:auto;width:100%;max-width:270px;justify-self:center}
  .steps{flex-direction:column;gap:6px}
  .stat{min-width:0;flex:1 1 40%}
  .filters{grid-template-columns:repeat(2,minmax(0,1fr))}
  .more-btn{grid-column:1/-1}
  .list{grid-template-columns:minmax(0,1fr)}
  .foot-grid{grid-template-columns:minmax(0,1fr);gap:22px}
}
@container results (max-width:900px){
  .week-grid{grid-template-columns:minmax(0,1fr)}
  .day{background:none;padding:0}
  .day.none{display:none}
  .day-head{font-size:1.02rem;padding:6px 2px 0;justify-content:flex-start;gap:8px}
  .d-short{display:none}
  .d-long{display:inline}
  .day-list{grid-template-columns:repeat(auto-fill,minmax(280px,1fr));gap:10px}
  .day .sess{box-shadow:var(--shadow)}
}
@container dlg (max-width:560px){
  .dlg-head,.dlg-body,.dlg-foot{padding-left:16px;padding-right:16px}
  .dlg-foot .btn{flex:1 1 auto}
  .dlg-foot .note{width:100%}
  .role-inline{width:100%}
  .role-inline select{flex:1;max-width:none}
  .pend li{grid-template-columns:1fr}
}
@media (max-width:600px){body:not(.phone) #viewBtn{display:none}}
@media (prefers-reduced-motion:reduce){*{transition:none!important}}
@media print{.brandbar,.appbar,.filters,.panel,.site-footer,.active-filters{display:none}.hero{background:none;color:#000;border:0}.hero-art{display:none}}
</style>
</head>
<body>
<a class="skip" href="#results">Skip to class list</a>
<div class="page" id="page">

<div class="brandbar">
  <div class="wrap brandbar-in">
    <a href="https://www.va.gov/hines-health-care/" target="_blank" rel="noopener" title="Edward Hines Jr. VA Hospital on VA.gov">
      <img class="va-logo" src="__IMG_LOGO__" width="230" height="46" alt="U.S. Department of Veterans Affairs, Veterans Health Administration, Edward Hines Jr. VA Hospital">
    </a>
    <nav class="brand-links" aria-label="Helpful links">
      <a href="https://dvagov.sharepoint.com/sites/HinesEHRM" target="_blank" rel="noopener">Hines EHRM SharePoint</a>
      <a href="#help">Get help</a>
    </nav>
  </div>
</div>

<header class="appbar" id="appbar">
  <div class="wrap appbar-in">
    <div class="appbar-title"><strong>Learning Lab Class Registration</strong><span id="appbarSub"></span></div>
    <div class="appbar-actions">
      <button type="button" class="btn btn-on-dark role-chip" id="roleChip">Choose your role</button>
      <button type="button" class="btn btn-on-dark" id="viewBtn" aria-pressed="false">
        <svg class="ico ico-phone" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><rect x="7" y="2" width="10" height="20" rx="2"/><path d="M11 18h2"/></svg>
        <svg class="ico ico-desk" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><rect x="2" y="4" width="20" height="13" rx="2"/><path d="M8 21h8M12 17v4"/></svg>
        <span class="view-label" id="viewLabel">Phone view</span>
      </button>
      <button type="button" class="btn btn-primary" id="pendingBtn">My pending list <span class="count" id="pendingCount">0/6</span></button>
    </div>
  </div>
</header>

<section class="hero" id="hero">
  <div class="wrap hero-in">
    <div class="hero-text">
      <p class="eyebrow">Federal EHR &middot; Super User Learning Lab</p>
      <h1>Learning Lab Class Registration</h1>
      <p class="hero-sub" id="heroSub">Edward Hines Jr. VA Hospital</p>
      <ol class="steps" aria-label="How registration works">
        <li>Choose your EHRM role</li>
        <li>Add up to 6 class sessions to your pending list</li>
        <li>Select <strong>Review Selections &amp; Confirm Availability</strong> &ndash; the Training App opens and checks your seats</li>
        <li>Press <strong>SUBMIT</strong> in the Training App &ndash; you are not registered until you see its confirmation screen</li>
      </ol>
      <div class="stats" id="stats"></div>
    </div>
    <img class="hero-art" src="__IMG_HERO__" width="345" height="240" alt="Race into the future: Federal EHR at Edward Hines Jr. VA Hospital, with the cheetah mascot sprinting in a racing suit">
  </div>
</section>

<main class="wrap" id="main">
  <section class="filters" aria-label="Find a class">
    <div class="field field-search">
      <label for="q">Search</label>
      <input id="q" type="search" placeholder="Class name, topic, workflow, or room" autocomplete="off">
    </div>
    <div class="field">
      <label for="fDate">Date</label>
      <select id="fDate"><option value="">All dates</option></select>
    </div>
    <div class="field">
      <label for="fLoc">Location</label>
      <select id="fLoc">
        <option value="">All locations</option>
        <option value="person">In person (Building 20)</option>
        <option value="virtual">Virtual</option>
      </select>
    </div>
    <div class="field">
      <label for="fTod">Time of day</label>
      <select id="fTod">
        <option value="">Any time</option>
        <option value="am">Morning (before noon)</option>
        <option value="pm">Afternoon (noon &ndash; 5 PM)</option>
        <option value="eve">Evening (after 5 PM)</option>
      </select>
    </div>
    <div class="field">
      <label for="fSort">Sort by</label>
      <select id="fSort">
        <option value="date">Date and time</option>
        <option value="name">Class name (A&ndash;Z)</option>
        <option value="loc">Location</option>
      </select>
    </div>
    <button type="button" class="btn more-btn" id="moreBtn" aria-expanded="false" aria-controls="panel">
      <svg class="ico" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><path d="M4 6h9M17 6h3M4 12h3M11 12h9M4 18h11M19 18h1"/><circle cx="15" cy="6" r="2"/><circle cx="9" cy="12" r="2"/><circle cx="17" cy="18" r="2"/></svg>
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
      <p class="result-note">Class times and rooms can change. Seats are shared by everyone in the classroom, whatever their role, and are checked live in the Training App before you submit.</p>
    </div>

    <aside class="panel" id="panel" aria-label="More filters" hidden>
      <div class="panel-head">
        <h2>More filters</h2>
        <div><button type="button" class="link" id="panelReset">Reset all</button><button type="button" class="x" id="panelClose" aria-label="Hide more filters">&times;</button></div>
      </div>
      <div class="psec">
        <h3>Calendar <button type="button" class="link" data-reset="when">Clear</button></h3>
        <div id="cal"></div>
        <p class="hint">Select days, a whole week (left labels), or a weekday name to narrow the list. Numbers show matching sessions.</p>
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
        <label class="check"><input type="checkbox" data-opt="multiOnly"> Multi-day classes only</label>
        <label class="check"><input type="checkbox" data-opt="repeatOnly"> Classes offered on more than one date</label>
        <label class="check"><input type="checkbox" data-opt="hideClash"> Hide sessions that overlap my pending list</label>
        <label class="check"><input type="checkbox" data-opt="hidePending"> Hide classes already on my pending list</label>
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
        <li><span class="fl">Email</span><a href="mailto:VHAHINInformaticsTrainingAndSupport@va.gov?subject=Learning%20Lab%20class%20registration">VHAHINInformaticsTrainingAndSupport@va.gov</a></li>
      </ul>
      <a class="foot-btn" href="https://dvagov.sharepoint.com/sites/HinesEHRM" target="_blank" rel="noopener">Visit the Hines EHRM SharePoint site</a>
    </section>
    <section aria-labelledby="fBefore">
      <h2 id="fBefore">Before your class</h2>
      <ul>
        <li>Complete the TMS course <strong>EHRM Sandbox Login and Orientation Video</strong> (NFED #4686318).</li>
        <li>Watch for your Sandbox provisioning email from VA-Account-Provisioning_US@oracle.com.</li>
        <li>Log in to your assigned Sandbox web portal before class day to confirm your access.</li>
        <li>Still can&rsquo;t log in? Contact the national <a href="mailto:VAEHRMSandbox@va.gov">VA EHRM Sandbox team</a>.</li>
      </ul>
    </section>
    <section aria-labelledby="fHow">
      <h2 id="fHow">How registration works</h2>
      <ol>
        <li><strong>On this page:</strong> choose your EHRM role, then add up to 6 class sessions to your pending list.</li>
        <li>Select <strong>Review Selections &amp; Confirm Availability</strong>. The Training App opens with your sessions filled in and checks that each one still has an open seat.</li>
        <li><strong>In the Training App:</strong> accept the agreement, review your sessions, and press <strong>SUBMIT</strong>. Your requests are sent for approval only when the app shows its confirmation screen.</li>
      </ol>
      <p class="fine" style="margin-top:10px">This page does not register you. Your pending list is saved only in this browser, and nothing is sent until you press SUBMIT in the Training App.</p>
    </section>
    <section aria-labelledby="fAbout">
      <h2 id="fAbout" class="sr-only">About this tool</h2>
      <img class="team-logo" src="__IMG_TEAM__" width="230" height="42" alt="Hines Analytics">
      <p>This registration page was designed and built by <strong>Hines Analytics</strong> at Edward Hines Jr. VA Hospital to make EHRM Learning Lab classes easy to find and request.</p>
      <p class="fine">Developer: Kyle J. Coder, Health Informatics</p>
      <ul class="plain">
        <li><a id="footApp" href="#" target="_blank" rel="noopener">Open the Training App</a></li>
        <li><a href="https://github.com/KCoderVA/578-EHRM-TrainingBookingApp" target="_blank" rel="noopener">Project source code (GitHub)</a></li>
        <li><a href="https://github.com/KCoderVA/578-EHRM-TrainingBookingApp/blob/main/LICENSE" target="_blank" rel="noopener">Apache 2.0 License</a></li>
      </ul>
    </section>
  </div>
  <div class="wrap foot-bottom">
    <span id="footStats"></span>
    <span><a href="https://www.va.gov/hines-health-care/" target="_blank" rel="noopener">Edward Hines Jr. VA Hospital</a> &middot; 5000 S. 5th Avenue, Hines, IL 60141 &middot; <a href="https://www.va.gov/" target="_blank" rel="noopener">U.S. Department of Veterans Affairs</a></span>
  </div>
</footer>
</div>

<!-- Role picker -->
<dialog id="roleDlg" aria-labelledby="roleTitle">
  <div class="dlg">
    <div class="dlg-head">
      <div>
        <h2 id="roleTitle">Which role are you training for?</h2>
        <p>Pick your EHRM role to see only the classes offered to it.</p>
      </div>
      <button type="button" class="x" id="roleClose" aria-label="Close" hidden>&times;</button>
    </div>
    <div class="dlg-body" id="rolePick">
      <div class="continue" id="roleContinue" hidden></div>
      <div class="notice notice-info"><strong>Check your role name carefully.</strong> Some roles have similar names but different class lists. For example, <em>Inpatient Nurse</em> and <em>Mental Health Nurse</em> share some classes, and each also has classes of its own. Pick the EHRM role you were assigned. If you are not sure, ask your supervisor.</div>
      <label for="roleSearch" class="sr-only">Search roles</label>
      <input id="roleSearch" class="role-search" type="search" placeholder="Type to search roles (for example: nurse, pharmacy, scheduler)" autocomplete="off">
      <div class="role-list" id="roleList"></div>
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

<!-- Pending list -->
<dialog id="pendingDlg" aria-labelledby="pendingTitle">
  <div class="dlg">
    <div class="dlg-head">
      <div>
        <h2 id="pendingTitle">My pending list</h2>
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
  base:     'https://apps.gov.powerapps.us/play/e/default-e95f1b23-abaf-45ee-821d-b7ab251ab3bf/a/d0958d55-fe85-425c-83f6-03c659bf4079',
  tenantId: 'e95f1b23-abaf-45ee-821d-b7ab251ab3bf',
  version:  '__EXPLORER_VERSION__',
  constants:{ div:'Edward Hines Jr. VA Hospital', cat:'Super User Learning Lab', desk:'Desk 1', asset:'Desk' }
};
const MAX_PENDING = 6;   // keeps the registration link comfortably short
const GLOBAL_KEYS = ['div','cat','desk','asset','src','ver'];
const ALL = '*';         // role value for "show every session"; a role is chosen when a session is added
const LS = { role:'llRegistration_role', pending:'llRegistration_pending', view:'llRegistration_view' };

/* ---------- helpers ---------- */
const $ = s => document.querySelector(s);
const esc = v => String(v).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const MONTHS = ['January','February','March','April','May','June','July','August','September','October','November','December'];
const DAYS = ['Sunday','Monday','Tuesday','Wednesday','Thursday','Friday','Saturday'];
const pd = iso => { const [y,m,d] = iso.split('-').map(Number); return new Date(y, m-1, d); };
const isoOf = dt => dt.getFullYear() + '-' + String(dt.getMonth()+1).padStart(2,'0') + '-' + String(dt.getDate()).padStart(2,'0');
const dayOf = iso => pd(iso).getDay();
const addDays = (iso, n) => { const x = pd(iso); x.setDate(x.getDate() + n); return isoOf(x); };
const mondayOf = iso => addDays(iso, -((dayOf(iso) + 6) % 7));
const fmtDate = (iso, short) => { const d = pd(iso), w = DAYS[d.getDay()], mo = MONTHS[d.getMonth()];
  return (short ? w.slice(0,3) : w) + ', ' + (short ? mo.slice(0,3) : mo) + ' ' + d.getDate(); };
const fmtLen = m => { const h = Math.floor(m/60), r = m%60; return (h ? h+' hr'+(h>1?'s':'') : '') + (h&&r ? ' ' : '') + (r ? r+' min' : ''); };
const mins = hhmm => { const [h,m] = hhmm.split(':').map(Number); return h*60+m; };
const plural = (n, w, p) => n + ' ' + (n === 1 ? w : (p || w + 's'));
const toggleIn = (set, v) => { if (set.has(v)) set.delete(v); else set.add(v); };
const byRoom = (a, b) => a.localeCompare(b, undefined, {numeric:true});
function toast(msg){ const t = $('#toast'); t.textContent = msg; t.classList.add('show'); clearTimeout(toast.t); toast.t = setTimeout(() => t.classList.remove('show'), 3600); }
function store(k, v){ try { localStorage.setItem(k, JSON.stringify(v)); } catch(e){} }
function recall(k){ try { return JSON.parse(localStorage.getItem(k)); } catch(e){ return null; } }

/* ---------- data model ---------- */
const ROLES = DATA.roles, S = DATA.sessions, DESC = DATA.desc, META = DATA.meta;
const byKey = {}, byRun = {}, roleCount = ROLES.map(() => 0);
S.forEach(s => {
  s.key = [s.sc, s.d, s.st, s.rnum].join('|');
  s.cls = s.grp || s.sc;                       // the days of a multi-day class share one class name
  s.roleNames = new Set(s.roles.map(i => ROLES[i]));
  const d = DESC[s.sc] || {};
  s.hay = [s.cls, s.loc, d.t || '', (d.wf || []).join(' '), d.track || '', d.svc || ''].join(' | ').toLowerCase();
  s.hayRoles = [...s.roleNames].join(' | ').toLowerCase();
  byKey[s.key] = s;
  if (s.runId != null) (byRun[s.runId] ||= []).push(s);
});
/* Multi-day classes: people sign up through Day 1 only (s.first). Adding it puts every day (s.parts) on the
   pending list, and each day is sent to the Training App as its own session. Day 2+ sessions (s.cont) appear
   only as "continues from Day 1" cards that open the Day 1 details. */
S.forEach(s => {
  s.parts = s.runId != null ? byRun[s.runId].slice().sort((a, b) => a.day - b.day) : [s];
  s.first = s.parts[0];
  s.cont = s.first !== s;
  if (!s.cont) s.roles.forEach(i => roleCount[i]++);
});
const ENTRIES = S.filter(s => !s.cont);
const LENS = [['short','Up to 2 hours'], ['mid','2 to 4 hours'], ['long','More than 4 hours']];
const lenOf = s => s.dur <= 120 ? 'short' : s.dur <= 240 ? 'mid' : 'long';
const todOf = s => { const m = mins(s.st); return m < 720 ? 'am' : m < 1020 ? 'pm' : 'eve'; };
const OPTS = { multiOnly:'Multi-day classes only', repeatOnly:'Offered on more than one date', hideClash:'Hiding overlaps with my list', hidePending:'Hiding classes on my list' };
const cmpDate = (a, b) => a.d.localeCompare(b.d) || a.st.localeCompare(b.st) || a.cls.localeCompare(b.cls);
const SORTS = {
  date: cmpDate,
  name: (a, b) => a.cls.localeCompare(b.cls) || cmpDate(a, b),
  loc:  (a, b) => byRoom(a.loc, b.loc) || cmpDate(a, b)
};

const state = {
  role:null, pending:[], phone:false, panel:false,
  q:'', dates:new Set(), loc:'', tod:'', sort:'date',
  classes:new Set(), rooms:new Set(), lens:new Set(), dows:new Set(),
  multiOnly:false, repeatOnly:false, hideClash:false, hidePending:false
};
const isAll = () => state.role === ALL;
const hasRole = () => state.role != null && !isAll();
const inScope = s => state.role == null || isAll() || s.first.roleNames.has(state.role);

function loadState(){
  const r = recall(LS.role);
  if (r === ALL || (typeof r === 'string' && ROLES.includes(r))) state.role = r;
  state.phone = recall(LS.view) === 'phone';
  const p = recall(LS.pending);
  if (hasRole() && Array.isArray(p)) state.pending = normalizePending(p);
}
function saveState(){ store(LS.role, state.role); store(LS.pending, state.pending); store(LS.view, state.phone ? 'phone' : 'full'); }
// Keeps every day of a multi-day class together and drops sessions no longer offered to the role.
function normalizePending(keys){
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
function pendingClasses(){ const out = []; pendingSessions().forEach(p => { if (!out.includes(p.first)) out.push(p.first); }); return out; }
const isPending = s => state.pending.includes(s.key);

function clashes(s){
  const f = s.first, own = new Set(f.parts.map(x => x.key)), out = [];
  pendingSessions().forEach(p => {
    if (own.has(p.key)) return;
    if (f.parts.some(d => p.d === d.d && mins(p.st) < mins(d.et) && mins(d.st) < mins(p.et))) out.push(p);
  });
  return out;
}
const sameClassPending = s => pendingClasses().filter(f => f !== s.first && f.cls === s.cls);

function addSession(s, prefix){
  const f = s.first, add = f.parts.filter(x => !isPending(x));
  if (state.pending.length + add.length > MAX_PENDING){
    toast('Your pending list holds up to ' + MAX_PENDING + ' sessions. Remove one, or finish registering for these in the Training App first.');
    return false;
  }
  state.pending.push(...add.map(x => x.key)); saveState(); refresh();
  toast((prefix || '') + (add.length > 1 ? 'Added all ' + add.length + ' days of ' + f.cls : 'Added ' + f.cls) + ' to your pending list (' + state.pending.length + ' of ' + MAX_PENDING + ').');
  return true;
}
function removeSession(s){
  const f = s.first, drop = new Set(f.parts.map(x => x.key));
  state.pending = state.pending.filter(k => !drop.has(k)); saveState(); refresh();
  toast(f.parts.length > 1 ? 'Removed all ' + f.parts.length + ' days of ' + f.cls + '.' : 'Removed ' + f.cls + ' from your pending list.');
}
function switchTo(s){
  const f = s.first;
  const freed = new Set(sameClassPending(f).flatMap(o => o.parts.map(x => x.key)));
  const keep = state.pending.filter(k => !freed.has(k));
  const add = f.parts.map(x => x.key).filter(k => !keep.includes(k));
  if (keep.length + add.length > MAX_PENDING){ toast('Not enough room on your pending list to switch dates.'); return; }
  state.pending = keep.concat(add); saveState(); refresh();
  toast('Switched to ' + f.parts.map(x => fmtDate(x.d, true)).join(' + ') + '.');
}

/* ---------- registration link ----------
   ACTIVE METHOD (long parameters, same contract as Explorer v5 and v6):
     ?tenantId=...&n=<count>&sc=...&role=...&d=...   item 2 uses sc_2, role_2, d_2 ... up to item 6.
     div, cat, desk, asset, src and ver are sent once (item 1 only). Blank values are skipped.
     Every day of a multi-day class is its own item (grp, day, days and run tie the days together). */
function sessionParams(s, role){
  const h = Math.floor(s.dur/60), m = s.dur%60;
  return {
    sc:s.sc, role:role,
    d:s.d, ed:s.d, st:s.st, et:s.et, sdt:s.d+'T'+s.st, edt:s.d+'T'+s.et,
    dow:s.dow, stx:s.stx, etx:s.etx,
    dur:s.dur, durtxt:h+' hours '+m+' minutes',
    bn:s.bn, bnum:s.bnum, rn:s.rn, rnum:s.rnum, fl:s.fl, loc:s.loc, cap:s.cap,
    qty:s.qty,
    grp:s.grp||'', day:s.day||'', days:s.days||'', run:s.run||'',
    div:APP.constants.div, cat:APP.constants.cat, desk:APP.constants.desk, asset:APP.constants.asset,
    key:[s.sc,role,s.d,s.st,s.rnum].join('|'), src:'html', ver:APP.version
  };
}
function buildRegistrationUrl(items){
  const parts = ['n='+items.length];
  items.forEach(({s, role}, i) => { const n = i+1, p = sessionParams(s, role);
    Object.entries(p).forEach(([k, v]) => {
      if (n > 1 && GLOBAL_KEYS.includes(k)) return;
      if (v === '' || v == null) return;
      parts.push((n > 1 ? k+'_'+n : k) + '=' + encodeURIComponent(v));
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
const registrationUrl = () => buildRegistrationUrl(pendingSessions().map(s => ({s, role:state.role})));

/* ---------- filtering ---------- */
let ctx = null;   // per-render cache
function buildCtx(){
  const scope = state.role == null ? [] : ENTRIES.filter(inScope);
  const offers = {}; scope.forEach(s => { offers[s.cls] = (offers[s.cls] || 0) + 1; });
  const pc = pendingClasses();
  ctx = { scope, offers, tokens: state.q.trim().toLowerCase().split(/\s+/).filter(Boolean),
          pendFirst: new Set(pc.map(f => f.key)), pendCls: new Set(pc.map(f => f.cls)) };
}
function whenOk(s, skip){
  if (skip !== 'dates' && state.dates.size && !state.dates.has(s.d)) return false;
  if (skip !== 'dows' && state.dows.size && !state.dows.has(dayOf(s.d))) return false;
  return true;
}
// skip leaves one filter out so its own options can show how many sessions each choice would give.
function matches(s, skip){
  if (ctx.tokens.length){ const h = isAll() ? s.hay + ' | ' + s.hayRoles : s.hay; if (!ctx.tokens.every(w => h.includes(w))) return false; }
  if (skip !== 'when' && !whenOk(s, skip)) return false;
  if (state.loc && (state.loc === 'virtual') !== !!s.virt) return false;
  if (state.tod && todOf(s) !== state.tod) return false;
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
function facet(skip, keyOf){ const c = {}; ctx.scope.forEach(s => { if (matches(s, skip)){ const k = keyOf(s); c[k] = (c[k] || 0) + 1; } }); return c; }
const panelCount = () => state.classes.size + state.rooms.size + state.lens.size + state.dows.size + (state.dates.size > 1 ? 1 : 0) + Object.keys(OPTS).filter(k => state[k]).length;
const anyFilter = () => !!(state.q.trim() || state.dates.size || state.loc || state.tod || panelCount());
function resetPanelFilters(){
  ['dates','classes','rooms','lens','dows'].forEach(k => state[k].clear());
  Object.keys(OPTS).forEach(k => { state[k] = false; });
  $('#classSearch').value = '';
}
function resetFilters(){ state.q = state.loc = state.tod = ''; $('#q').value = ''; resetPanelFilters(); }
function pruneFilters(){
  const scope = ENTRIES.filter(inScope);
  const keep = (set, vals) => [...set].forEach(v => { if (!vals.has(v)) set.delete(v); });
  keep(state.dates, new Set(scope.map(s => s.d)));
  keep(state.classes, new Set(scope.map(s => s.cls)));
  keep(state.rooms, new Set(scope.map(s => s.loc)));
}
function unset(f, v){
  if (f === 'opt') state[v] = false;
  else if (f === 'dows') state.dows.delete(+v);
  else state[f].delete(v);
}
function resetFacet(k){
  if (k === 'when'){ state.dates.clear(); state.dows.clear(); }
  else state[k].clear();
}

/* ---------- rendering ---------- */
function refresh(){
  buildCtx();
  renderHeader(); renderStats(); renderQuick(); renderActive(); renderList();
  if (state.panel) renderPanel();
  if ($('#detailDlg').open) renderDetail(byKey[$('#detailDlg').dataset.key]);
  if ($('#pendingDlg').open) renderPending();
}
function renderHeader(){
  const chip = $('#roleChip');
  chip.textContent = state.role == null ? 'Choose your role' : isAll() ? 'Role: All roles' : 'Role: ' + state.role;
  chip.title = state.role == null ? 'Choose your role' : isAll() ? 'Showing every session. Select to choose your role.' : 'Your role: ' + state.role + ' (select to change)';
  $('#appbarSub').textContent = state.role == null ? '' : isAll() ? 'Showing every role' : 'Role: ' + state.role;
  $('#pendingCount').textContent = state.pending.length + '/' + MAX_PENDING;
}
function renderStats(){
  const ents = state.role == null ? ENTRIES : ctx.scope, days = new Set();
  ents.forEach(s => s.parts.forEach(p => days.add(p.d)));
  const tiles = [
    [ents.length, hasRole() ? 'Sessions for your role' : 'Class sessions'],
    [new Set(ents.map(s => s.cls)).size, 'Classes'],
    [days.size, 'Class days'],
    hasRole() ? [MAX_PENDING, 'Max per request'] : [ROLES.length, 'Roles']
  ];
  $('#stats').innerHTML = tiles.map(([n, l]) => '<div class="stat"><b>'+n+'</b><span>'+l+'</span></div>').join('');
}
function renderQuick(){
  const dates = [...new Set(ctx.scope.map(s => s.d))].sort(), sel = $('#fDate');
  let h = '<option value="">All dates</option>';
  if (state.dates.size > 1) h += '<option value="__multi">' + state.dates.size + ' dates selected</option>';
  sel.innerHTML = h + dates.map(d => '<option value="'+d+'">'+esc(fmtDate(d, true))+'</option>').join('');
  sel.value = state.dates.size > 1 ? '__multi' : state.dates.size ? [...state.dates][0] : '';
  $('#fLoc').value = state.loc; $('#fTod').value = state.tod; $('#fSort').value = state.sort;
  $('#q').placeholder = isAll() ? 'Class name, topic, room, or role' : 'Class name, topic, workflow, or room';
  const n = panelCount(), badge = $('#moreCount');
  badge.textContent = n; badge.hidden = !n;
  $('#moreBtn').setAttribute('aria-expanded', String(state.panel));
  $('#moreLabel').textContent = state.panel ? 'Hide filters' : 'More filters';
}
function renderActive(){
  const chips = [];
  if (state.dates.size > 1) [...state.dates].sort().forEach(d => chips.push(['dates', d, fmtDate(d, true)]));
  [...state.dows].sort().forEach(d => chips.push(['dows', d, DAYS[d] + 's only']));
  [...state.classes].sort().forEach(c => chips.push(['classes', c, c]));
  [...state.rooms].sort(byRoom).forEach(r => chips.push(['rooms', r, r]));
  LENS.forEach(([k, l]) => { if (state.lens.has(k)) chips.push(['lens', k, l]); });
  Object.entries(OPTS).forEach(([k, l]) => { if (state[k]) chips.push(['opt', k, l]); });
  const box = $('#activeFilters');
  box.hidden = !chips.length;
  box.innerHTML = chips.length ? '<span class="af-label">More filters:</span>'
    + chips.map(([f, v, l]) => '<button type="button" class="af-chip" data-unset="'+f+'" data-val="'+esc(v)+'" aria-label="Remove filter: '+esc(l)+'">'+esc(l)+' <span aria-hidden="true">&times;</span></button>').join('')
    + '<button type="button" class="link" data-clear>Clear all filters</button>' : '';
}
function card(s, withDate){
  const added = ctx.pendFirst.has(s.key), multi = s.parts.length > 1, clash = !added && clashes(s).length;
  const tags = [];
  if (multi) tags.push('<span class="pill pill-multi">' + s.parts.length + '-day class</span>');
  if (s.virt) tags.push('<span class="pill pill-virtual">Virtual</span>');
  if (isAll()) tags.push('<span class="pill pill-roles">' + plural(s.roles.length, 'role') + '</span>');
  if (added) tags.push('<span class="pill pill-ok">&#10003; On my pending list</span>');
  else if (clash) tags.push('<span class="pill pill-warn">Overlaps my list</span>');
  const later = multi ? '<span class="sess-days">' + s.parts.slice(1).map(x => '+ Day '+x.day+': '+esc(fmtDate(x.d, true))+', '+esc(x.stx)+' &ndash; '+esc(x.etx)).join('<br>') + '</span>' : '';
  return '<button type="button" class="sess'+(multi ? ' multi' : '')+(added ? ' added' : '')+'" data-id="'+s.id+'">'
    + '<span class="sess-when"><span class="sess-time">'+(withDate ? esc(fmtDate(s.d, true))+' &middot; ' : '')+(multi ? 'Day 1: ' : '')+esc(s.stx)+' &ndash; '+esc(s.etx)+'</span>'
    + '<span class="sess-len">'+fmtLen(s.dur)+'</span></span>'
    + '<span class="sess-name">'+esc(s.cls)+'</span>'
    + '<span class="sess-meta">'+esc(s.loc)+'</span>' + later
    + (tags.length ? '<span class="sess-tags">'+tags.join('')+'</span>' : '') + '</button>';
}
function contCard(c){
  const f = c.first, added = ctx.pendFirst.has(f.key);
  return '<button type="button" class="sess cont'+(added ? ' added' : '')+'" data-id="'+f.id+'" aria-label="'
    + esc(c.cls + ', day ' + c.day + ' of ' + f.parts.length + '. Sign up through day 1 on ' + fmtDate(f.d) + '.') + '">'
    + '<span class="sess-when"><span class="sess-time">Day '+c.day+': '+esc(c.stx)+' &ndash; '+esc(c.etx)+'</span><span class="pill pill-multi">Day '+c.day+' of '+f.parts.length+'</span></span>'
    + '<span class="sess-name">'+esc(c.cls)+'</span>'
    + '<span class="sess-meta">'+esc(c.loc)+'</span>'
    + '<span class="sess-days">'+(added ? '&#10003; On my pending list with Day 1' : 'Continues from Day 1 on '+esc(fmtDate(f.d, true))+'. Sign up through Day 1.')+'</span></button>';
}
function renderList(){
  const box = $('#results');
  if (state.role == null){
    box.innerHTML = '<div class="empty">Choose your role to see your classes. <button type="button" class="link" data-role-open>Choose role</button></div>';
    $('#resultCount').textContent = ''; $('#clearFilters').hidden = true; return;
  }
  const list = visibleEntries(), conts = state.sort === 'date' ? visibleConts() : [];
  const total = ctx.scope.length, active = anyFilter(), who = isAll() ? 'all roles' : esc(state.role);
  $('#clearFilters').hidden = !active;
  $('#resultCount').innerHTML = (active ? 'Showing <strong>'+list.length+'</strong> of '+plural(total, 'class session') : '<strong>'+plural(total, 'class session')+'</strong> offered') + ' for ' + who;
  if (!list.length && !conts.length){ box.innerHTML = '<div class="empty">No sessions match these filters. <button type="button" class="link" data-clear>Clear all filters</button></div>'; return; }
  if (state.sort !== 'date'){ box.innerHTML = '<div class="list">' + list.map(s => card(s, true)).join('') + '</div>'; return; }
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
const weekCols = () => S.some(s => inScope(s) && dayOf(s.d) % 6 === 0) ? [1,2,3,4,5,6,0] : [1,2,3,4,5];
const weekLabel = m => 'Week of ' + MONTHS[pd(m).getMonth()] + ' ' + pd(m).getDate();

/* ---------- filter panel ---------- */
function renderPanel(){
  renderCalendar(); renderClassList(); renderChips();
  document.querySelectorAll('[data-opt]').forEach(i => { i.checked = !!state[i.dataset.opt]; });
}
function renderCalendar(){
  const box = $('#cal'), has = new Set(ctx.scope.map(s => s.d));
  const span = [...new Set(S.filter(inScope).map(s => s.d))].sort();
  if (!span.length){ box.innerHTML = ''; return; }
  const counts = facet('dates', s => s.d);
  const cols = weekCols();
  let h = '<div class="cal" style="--cols:'+cols.length+'"><span></span>'
    + cols.map(c => '<button type="button" class="cal-dow" data-dow="'+c+'" aria-pressed="'+state.dows.has(c)+'" title="Only '+DAYS[c]+'s">'+DAYS[c].slice(0,3)+'</button>').join('');
  for (let m = mondayOf(span[0]); m <= span[span.length - 1]; m = addDays(m, 7)){
    const wdates = cols.map(c => addDays(m, (c + 6) % 7)), wk = pd(m);
    const avail = wdates.filter(d => has.has(d)), on = avail.length > 0 && avail.every(d => state.dates.has(d));
    h += '<button type="button" class="cal-week" data-week="'+avail.join(',')+'" aria-pressed="'+on+'"'+(avail.length ? '' : ' disabled')
      + ' title="Select the week of '+esc(fmtDate(m))+'">'+MONTHS[wk.getMonth()].slice(0,3)+' '+wk.getDate()+'</button>';
    h += wdates.map(d => {
      const n = counts[d] || 0, sel = state.dates.has(d), dd = pd(d).getDate();
      if (!has.has(d)) return '<span class="cal-day off" aria-hidden="true">'+dd+'</span>';
      return '<button type="button" class="cal-day lv'+(n ? (n < 4 ? 1 : n < 8 ? 2 : 3) : 0)+(sel ? ' sel' : '')+'" data-cal="'+d+'" aria-pressed="'+sel+'"'
        + ' aria-label="'+esc(fmtDate(d))+': '+plural(n, 'session')+'"'+(n || sel ? '' : ' disabled')+'><b>'+dd+'</b><small>'+(n || '')+'</small></button>';
    }).join('');
  }
  box.innerHTML = h + '</div>';
}
function renderClassList(){
  const list = $('#classList'), top = list.scrollTop, counts = facet('classes', s => s.cls);
  const q = $('#classSearch').value.trim().toLowerCase();
  const names = [...new Set(ctx.scope.map(s => s.cls))].sort((a, b) => a.localeCompare(b)).filter(n => !q || n.toLowerCase().includes(q));
  list.innerHTML = names.length ? names.map(n => { const c = counts[n] || 0;
    return '<label class="check'+(c ? '' : ' zero')+'"><input type="checkbox" data-class="'+esc(n)+'"'+(state.classes.has(n) ? ' checked' : '')+'><span>'+esc(n)+'</span><small>'+c+'</small></label>'; }).join('')
    : '<p class="check muted">No classes match.</p>';
  list.scrollTop = top;
  $('#classCount').innerHTML = state.classes.size ? state.classes.size + ' selected &middot; <button type="button" class="link" data-reset="classes">Clear</button>' : '';
}
function chip(f, v, label, n){
  const on = state[f].has(v);
  return '<button type="button" class="chip" data-facet="'+f+'" data-val="'+esc(v)+'" aria-pressed="'+on+'"'+(n || on ? '' : ' disabled')+'>'+esc(label)+'<small>'+n+'</small></button>';
}
function renderChips(){
  const rc = facet('rooms', s => s.loc), lc = facet('lens', lenOf);
  $('#roomChips').innerHTML = [...new Set(ctx.scope.map(s => s.loc))].sort(byRoom)
    .map(r => chip('rooms', r, r.replace(/^Building (\d+) - /, 'Bldg $1 \u00b7 '), rc[r] || 0)).join('');
  $('#lenChips').innerHTML = LENS.map(([k, l]) => chip('lens', k, l, lc[k] || 0)).join('');
}
function togglePanel(){
  state.panel = !state.panel;
  $('#panel').hidden = !state.panel;
  $('#layout').classList.toggle('with-panel', state.panel);
  refresh();
  if (state.panel && getComputedStyle($('#layout')).gridTemplateColumns.trim().split(/\s+/).length === 1) $('#panel').scrollIntoView({block:'nearest'});
}
// Re-rendering the panel replaces its buttons, so put keyboard focus back on the same control.
function keepFocus(fn){
  const a = document.activeElement, keys = ['data-cal','data-week','data-dow','data-facet','data-val','data-class','data-opt','data-reset'];
  const sel = a && a.closest && a.closest('#panel') ? keys.filter(k => a.hasAttribute(k)).map(k => '['+k+'="'+CSS.escape(a.getAttribute(k))+'"]').join('') : '';
  fn();
  if (sel){ const el = document.querySelector('#panel ' + sel); if (el && !el.disabled) el.focus(); }
}

/* ---------- role picker ---------- */
let roleTarget = null;
function openRole(){
  $('#rolePick').hidden = false; $('#roleConfirm').hidden = true; $('#roleFoot').hidden = isAll();
  $('#roleClose').hidden = state.role == null;
  const cont = $('#roleContinue');
  cont.hidden = state.role == null;
  if (isAll()) cont.innerHTML = '<span>You are viewing <strong>every session for every role</strong>. Pick your role below to see only your classes.</span><button type="button" class="btn" data-close>Keep showing all</button>';
  else if (state.role != null) cont.innerHTML = '<span>Current role: <strong>'+esc(state.role)+'</strong></span><button type="button" class="btn" data-close>Keep this role</button>';
  $('#roleAllBtn').textContent = 'Show all ' + ENTRIES.length + ' sessions';
  $('#roleSearch').value = ''; renderRoles();
  const dlg = $('#roleDlg'); showDlg(dlg);
  $('#roleSearch').focus();
}
function renderRoles(){
  const raw = $('#roleSearch').value, q = raw.trim().toLowerCase().split(/\s+/).filter(Boolean);
  const hits = ROLES.map((r, i) => ({r, n:roleCount[i]})).filter(x => q.every(w => x.r.toLowerCase().includes(w)));
  $('#roleList').innerHTML = hits.length
    ? hits.map(x => '<button type="button" class="role-btn" data-pick="'+esc(x.r)+'"'+(x.r === state.role ? ' aria-current="true"' : '')+'><span>'+esc(x.r)+'</span><small>'+plural(x.n, 'session')+'</small></button>').join('')
    : '<p class="empty">No roles match &ldquo;'+esc(raw)+'&rdquo;.</p>';
}
function pickRole(r){
  if (r === state.role){ $('#roleDlg').close(); return; }
  if (state.pending.length){
    roleTarget = r;
    $('#rolePick').hidden = true; $('#roleFoot').hidden = true;
    const c = $('#roleConfirm'); c.hidden = false;
    c.innerHTML = '<div class="notice notice-warn"><strong>'+(r === ALL ? 'Showing all sessions' : 'Changing your role')+' will clear your pending list.</strong><br>'
      + 'You have '+plural(state.pending.length, 'session')+' saved for <strong>'+esc(state.role)+'</strong>. Registrations are submitted one role at a time.'
      + ' To keep them, finish registering for them in the Training App first (press SUBMIT there), then come back.</div>'
      + '<div class="confirm-actions"><button type="button" class="btn" id="roleKeep">Keep '+esc(state.role)+'</button>'
      + '<button type="button" class="btn btn-primary" id="roleSwitch">'+(r === ALL ? 'Show all sessions' : 'Change to '+esc(r))+' and clear my list</button></div>';
    $('#roleKeep').focus();
    return;
  }
  setRole(r);
}
function setRole(r, opt){
  opt = opt || {};
  const cleared = state.pending.length > 0;
  state.role = r; state.pending = [];
  if (opt.keep) pruneFilters(); else resetFilters();
  saveState(); refresh();
  if ($('#roleDlg').open) $('#roleDlg').close();
  if (!opt.quiet) toast((r === ALL ? 'Showing every session for every role.' : 'Showing classes for ' + r + '.') + (cleared ? ' Your pending list was cleared.' : ''));
}

/* ---------- details popup ---------- */
function openDetail(s){
  const f = s.first, dlg = $('#detailDlg');
  dlg.dataset.key = f.key; renderDetail(f);
  showDlg(dlg);
  dlg.querySelector('.x').focus();
  dlg.querySelector('.dlg-body').scrollTop = 0;
}
const fact = (t, v) => '<div><dt>'+t+'</dt><dd>'+v+'</dd></div>';
function renderDetail(s){
  if (!s) return;
  s = s.first;
  const d = DESC[s.sc] || {}, multi = s.parts.length > 1, added = ctx.pendFirst.has(s.key);
  const needed = added ? 0 : s.parts.filter(x => !isPending(x)).length;
  const clash = clashes(s), dup = added ? [] : sameClassPending(s), rooms = [...new Set(s.parts.map(x => x.loc))];
  $('#detailTitle').textContent = s.cls;
  $('#detailSub').textContent = multi ? s.parts.length + '-day class \u00b7 ' + s.parts.map(x => fmtDate(x.d, true)).join(' and ')
                                      : fmtDate(s.d) + ' \u00b7 ' + s.stx + ' \u2013 ' + s.etx;
  let h = '<dl class="facts">';
  if (multi) s.parts.forEach(x => { h += fact('Day ' + x.day, esc(fmtDate(x.d, true)) + '<br>' + esc(x.stx) + ' &ndash; ' + esc(x.etx)); });
  else h += fact('Date', esc(fmtDate(s.d))) + fact('Time', esc(s.stx) + ' &ndash; ' + esc(s.etx));
  h += fact(multi ? 'Total class time' : 'Length', fmtLen(s.parts.reduce((t, x) => t + x.dur, 0)))
    + fact('Location', rooms.map(esc).join('<br>'))
    + fact('Classroom seats', s.cap ? s.cap + ' in total' + (s.roles.length > 1 ? ', shared by all roles' : '') : '&ndash;')
    + fact(isAll() ? 'Offered to' : 'Your role', isAll() ? plural(s.roles.length, 'role') : esc(state.role))
    + '</dl>';
  if (s.roles.length > 1) h += '<div class="notice notice-info"><strong>One classroom, one instructor.</strong> '
    + (s.cap ? 'The ' + s.cap + ' seats in this session are' : 'The seats in this session are') + ' shared by everyone attending from all '
    + s.roles.length + ' roles it is offered to. When the room is full, no one can register, whatever their role. The Training App checks open seats live before you submit.</div>';
  if (added) h += '<div class="notice notice-ok">&#10003; ' + (multi ? 'All ' + s.parts.length + ' days of this class are' : 'This session is') + ' on your pending list.</div>';
  if (multi) h += '<div class="notice notice-info"><strong>One sign-up covers all ' + s.parts.length + ' days.</strong> You sign up through Day 1, and '
    + (s.parts.length === 2 ? 'Day 2 is' : 'Days 2&ndash;' + s.parts.length + ' are') + ' added to your pending list automatically (' + s.parts.length + ' of your ' + MAX_PENDING + ' spots). Plan to attend every day:<ul>'
    + s.parts.map(x => '<li><strong>Day ' + x.day + ':</strong> ' + esc(fmtDate(x.d)) + ', ' + esc(x.stx) + ' &ndash; ' + esc(x.etx) + (rooms.length > 1 ? ' (' + esc(x.loc) + ')' : '') + '</li>').join('') + '</ul></div>';
  if (clash.length) h += '<div class="notice notice-warn"><strong>Time conflict:</strong> this overlaps with '
    + clash.map(c => esc(c.cls) + (c.parts.length > 1 ? ' (Day ' + c.day + ')' : '') + ' on ' + esc(fmtDate(c.d, true)) + ', ' + esc(c.stx) + ' &ndash; ' + esc(c.etx)).join('; ') + ' on your pending list.</div>';
  if (dup.length) h += '<div class="notice notice-warn">You already have <strong>' + esc(s.cls) + '</strong> on your pending list for ' + esc(dup[0].parts.map(x => fmtDate(x.d, true)).join(' + ')) + '. You can switch to this date instead.</div>';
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
  if (isAll()){
    const names = s.roles.map(i => ROLES[i]).sort((a, b) => a.localeCompare(b));
    f = '<label class="role-inline">Your role <select id="addRole"><option value="">Choose your role&hellip;</option>'
      + names.map(r => '<option value="' + esc(r) + '">' + esc(r) + '</option>').join('') + '</select></label>'
      + '<button type="button" class="btn btn-primary" data-act="addAs" id="addAsBtn" disabled>Add this session to my pending list' + (multi ? ' (all ' + s.parts.length + ' days)' : '') + '</button>';
  } else if (added){
    f = '<span class="note">' + (multi ? 'Removing it removes all ' + s.parts.length + ' days.' : '') + '</span>'
      + '<button type="button" class="btn btn-remove" data-act="remove">Remove from my pending list</button>'
      + '<button type="button" class="btn btn-primary" data-act="viewlist">View my pending list</button>';
  } else if (dup.length){
    f = '<span class="note">Your pending list keeps one date per class.</span><button type="button" class="btn" data-close>Close</button><button type="button" class="btn btn-primary" data-act="switch">Switch to this date</button>';
  } else if (state.pending.length + needed > MAX_PENDING){
    f = '<span class="note">Your pending list is full (' + state.pending.length + ' of ' + MAX_PENDING + (needed > 1 ? '; this class needs ' + needed + ' spots' : '') + '). Remove a session, or finish registering for these in the Training App first.</span>'
      + '<button type="button" class="btn" data-act="viewlist">View my pending list</button>';
  } else {
    f = '<span class="note">' + (state.pending.length + needed) + ' of ' + MAX_PENDING + ' after adding</span><button type="button" class="btn" data-close>Close</button>'
      + '<button type="button" class="btn btn-primary" data-act="add">Add this session to my pending list' + (needed > 1 ? ' (all ' + needed + ' days)' : '') + '</button>';
  }
  $('#detailFoot').innerHTML = f;
}

/* ---------- pending list popup ---------- */
let submitted = false;
function openPending(){ submitted = false; renderPending(); const dlg = $('#pendingDlg'); showDlg(dlg); dlg.querySelector('.x').focus(); }
function renderPending(){
  const groups = pendingClasses(), count = state.pending.length;
  $('#pendingSub').innerHTML = hasRole()
    ? plural(count, 'session') + ' of ' + MAX_PENDING + ' &middot; Registering as <strong>' + esc(state.role) + '</strong> &middot; <button type="button" class="link" data-role-open>Change role</button>'
    : 'You choose your role when you add your first session.';
  if (submitted){
    $('#pendingBody').innerHTML = '<div class="notice notice-warn"><strong>You are not registered yet. Step 2 of 2: finish in the Training App.</strong><br>'
      + 'The Training App is opening in a new tab with your sessions filled in. It checks that each session still has an open seat.'
      + ' Accept the agreement, review your sessions, and press <strong>SUBMIT</strong>. Your requests are sent for approval only when the app shows its confirmation screen.</div>'
      + '<p>Did the app not open? Your browser may have blocked it. <a href="' + esc(registrationUrl()) + '" target="_blank" rel="noopener">Open the Training App again</a>.</p>'
      + '<p>After you see the confirmation screen in the app, clear this list. You can come back any time to register for more classes, or for a different role.</p>';
    $('#pendingFoot').innerHTML = '<button type="button" class="btn" data-act="back">Back to my list</button><button type="button" class="btn btn-primary" data-act="clear">I pressed SUBMIT in the app &ndash; clear my list</button>';
    return;
  }
  let h;
  if (!groups.length){
    h = '<div class="empty">Your pending list is empty.<br>Open any class and choose <strong>Add this session to my pending list</strong>.</div>';
  } else {
    h = '<div class="notice notice-warn"><strong>Not submitted yet.</strong> These sessions are only saved in this browser. To request them, select <strong>Review Selections &amp; Confirm Availability</strong>, then press <strong>SUBMIT</strong> in the Training App.</div>'
      + '<ul class="pend">' + groups.map(f => {
      const multi = f.parts.length > 1, rooms = [...new Set(f.parts.map(x => x.loc))];
      return '<li><button type="button" class="open" data-id="' + f.id + '"><span class="what">' + esc(f.cls)
        + (multi ? '<span class="pill pill-multi">' + f.parts.length + '-day class &middot; uses ' + f.parts.length + ' spots</span>' : '') + '</span>'
        + f.parts.map(x => '<span class="when">' + (multi ? 'Day ' + x.day + ' &middot; ' : '') + esc(fmtDate(x.d, true)) + ' &middot; ' + esc(x.stx) + ' &ndash; ' + esc(x.etx) + '</span>').join('')
        + '<span class="where">' + rooms.map(esc).join(', ') + ' &middot; ' + fmtLen(f.parts.reduce((t, x) => t + x.dur, 0)) + (multi ? ' in total' : '') + '</span></button>'
        + '<button type="button" class="btn btn-remove" data-remove="' + f.id + '" aria-label="Remove ' + esc(f.cls) + '">Remove</button></li>';
    }).join('') + '</ul>';
    const items = pendingSessions(), warn = [];
    items.forEach((a, i) => items.slice(i + 1).forEach(b => {
      if (a.first !== b.first && a.d === b.d && mins(a.st) < mins(b.et) && mins(b.st) < mins(a.et)) warn.push(esc(a.cls) + ' and ' + esc(b.cls) + ' overlap on ' + esc(fmtDate(a.d, true)) + '.');
    }));
    if (warn.length) h += '<div class="notice notice-warn" style="margin-top:12px"><strong>Please check:</strong><ul>' + warn.map(w => '<li>' + w + '</li>').join('') + '</ul></div>';
    h += '<div class="next"><strong>What happens next</strong><ol>'
      + '<li>Select <strong>Review Selections &amp; Confirm Availability</strong>. The Training App opens in a new tab with these sessions filled in, and checks that each one still has an open seat. Seats are shared by everyone in the classroom, whatever their role.</li>'
      + '<li>In the app, accept the agreement, review your sessions, and press <strong>SUBMIT</strong>. <strong>You are not registered until the app shows its confirmation screen.</strong></li>'
      + '<li>The app keeps your role as <strong>' + esc(state.role) + '</strong>. To register for a different role, come back to this page afterward.</li></ol></div>';
  }
  $('#pendingBody').innerHTML = h;
  $('#pendingFoot').innerHTML = groups.length
    ? '<button type="button" class="btn" data-close>Keep browsing</button><a class="btn btn-primary" id="submitBtn" href="' + esc(registrationUrl()) + '" target="_blank" rel="noopener" title="Opens the Training App in a new tab. Nothing is submitted yet.">Review Selections &amp; Confirm Availability &#8599;</a>'
    : '<button type="button" class="btn btn-primary" data-close>Browse classes</button>';
}

/* ---------- page chrome ---------- */
// Popups can stack (for example, a class opened from the pending list), so Escape closes only the top one.
const dlgStack = [];
function showDlg(dlg){ if (!dlg.open){ dlg.showModal(); dlgStack.push(dlg); } }
function applyView(){
  document.body.classList.toggle('phone', state.phone);
  const b = $('#viewBtn');
  $('#viewLabel').textContent = state.phone ? 'Full-width view' : 'Phone view';
  b.title = state.phone ? 'Switch back to the full-width view' : 'Preview this page at phone size';
  b.setAttribute('aria-label', b.title);
  setAppbarHeight();
}
function setAppbarHeight(){ document.documentElement.style.setProperty('--appbar-h', $('#appbar').offsetHeight + 'px'); }
function renderFooter(){
  const classes = new Set(ENTRIES.map(s => s.cls)).size;
  $('#footStats').textContent = 'Schedule updated ' + META.updated + ' \u00b7 ' + plural(ENTRIES.length, 'class session') + ' \u00b7 '
    + plural(classes, 'class', 'classes') + ' \u00b7 ' + plural(ROLES.length, 'role') + ' \u00b7 Page ' + APP.version + ', built ' + META.built;
  $('#footApp').href = APP.base + '?tenantId=' + APP.tenantId;
}

/* ---------- events ---------- */
document.addEventListener('click', e => {
  const t = e.target.closest('button,a'); if (!t) return;
  const dlg = t.closest('dialog');
  if (t.hasAttribute('data-close')){ if (dlg) dlg.close(); return; }
  if (t.hasAttribute('data-role-open')){ openRole(); return; }
  if (t.hasAttribute('data-clear') || t.id === 'clearFilters'){ resetFilters(); refresh(); return; }
  if (t.dataset.pick != null){ pickRole(t.dataset.pick); return; }
  if (t.id === 'roleKeep'){ openRole(); return; }
  if (t.id === 'roleSwitch'){ setRole(roleTarget); return; }
  if (t.dataset.remove != null){ removeSession(S[+t.dataset.remove]); return; }
  if (t.dataset.id != null){ openDetail(S[+t.dataset.id]); return; }
  if (t.id === 'submitBtn'){ submitted = true; setTimeout(renderPending, 0); return; }
  if (t.id === 'moreBtn' || t.id === 'panelClose'){ togglePanel(); return; }
  if (t.id === 'panelReset'){ resetPanelFilters(); refresh(); return; }
  if (t.id === 'viewBtn'){ state.phone = !state.phone; saveState(); applyView(); return; }
  if (t.dataset.reset){ keepFocus(() => { resetFacet(t.dataset.reset); refresh(); }); return; }
  if (t.dataset.cal){ keepFocus(() => { toggleIn(state.dates, t.dataset.cal); refresh(); }); return; }
  if (t.dataset.week != null){
    keepFocus(() => { const ds = t.dataset.week.split(',').filter(Boolean), on = ds.every(d => state.dates.has(d));
      ds.forEach(d => { if (on) state.dates.delete(d); else state.dates.add(d); }); refresh(); });
    return;
  }
  if (t.dataset.dow != null){ keepFocus(() => { toggleIn(state.dows, +t.dataset.dow); refresh(); }); return; }
  if (t.dataset.facet){ keepFocus(() => { toggleIn(state[t.dataset.facet], t.dataset.val); refresh(); }); return; }
  if (t.dataset.unset){ unset(t.dataset.unset, t.dataset.val); refresh(); return; }
  const act = t.dataset.act;
  if (!act) return;
  const s = byKey[$('#detailDlg').dataset.key];
  const added = () => { $('#detailDlg').close(); openPending(); };
  if (act === 'add'){ if (addSession(s)) added(); }
  else if (act === 'addAs'){ const r = $('#addRole').value; if (!r) return; setRole(r, {keep:true, quiet:true}); if (addSession(s, 'Your role is now ' + r + '. ')) added(); }
  else if (act === 'remove') removeSession(s);
  else if (act === 'switch') switchTo(s);
  else if (act === 'viewlist'){ $('#detailDlg').close(); openPending(); }
  else if (act === 'back'){ submitted = false; renderPending(); }
  else if (act === 'clear'){ state.pending = []; saveState(); submitted = false; refresh(); $('#pendingDlg').close(); toast('Your pending list was cleared.'); }
});
document.addEventListener('change', e => {
  const t = e.target;
  if (t.dataset.class != null){ keepFocus(() => { toggleIn(state.classes, t.dataset.class); refresh(); }); return; }
  if (t.dataset.opt){ keepFocus(() => { state[t.dataset.opt] = t.checked; refresh(); }); return; }
  if (t.id === 'addRole') $('#addAsBtn').disabled = !t.value;
});
['detailDlg','pendingDlg','roleDlg'].forEach(id => {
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
$('#roleSearch').addEventListener('keydown', e => { if (e.key === 'Enter'){ const b = $('#roleList .role-btn'); if (b){ e.preventDefault(); b.click(); } } });
$('#roleChip').addEventListener('click', openRole);
$('#pendingBtn').addEventListener('click', openPending);
let qTimer;
$('#q').addEventListener('input', e => { clearTimeout(qTimer); qTimer = setTimeout(() => { state.q = e.target.value; refresh(); }, 150); });
$('#fDate').addEventListener('change', e => { const v = e.target.value; if (v === '__multi') return; state.dates.clear(); if (v) state.dates.add(v); refresh(); });
$('#fLoc').addEventListener('change', e => { state.loc = e.target.value; refresh(); });
$('#fTod').addEventListener('change', e => { state.tod = e.target.value; refresh(); });
$('#fSort').addEventListener('change', e => { state.sort = e.target.value; refresh(); });
$('#classSearch').addEventListener('input', () => { if (ctx) renderClassList(); });
document.addEventListener('keydown', e => {
  if (e.key === '/' && !e.target.closest('input,select,textarea') && !document.querySelector('dialog[open]')){ e.preventDefault(); $('#q').focus(); }
});
window.addEventListener('resize', setAppbarHeight);
if ('IntersectionObserver' in window){
  new IntersectionObserver(es => { $('#appbar').classList.toggle('scrolled', !es[0].isIntersecting); }, {rootMargin:'-80px 0px 0px 0px'}).observe($('#hero'));
}

/* ---------- start ---------- */
(function init(){
  $('#heroSub').textContent = 'Edward Hines Jr. VA Hospital \u00b7 ' + fmtDate(META.first, true) + ' \u2013 ' + fmtDate(META.last, true) + ', ' + META.last.slice(0, 4)
    + ' \u00b7 Schedule updated ' + META.updated;
  loadState(); applyView(); renderFooter(); refresh();
  if (state.role == null) openRole();
})();
</script>
</body>
</html>
"""

if __name__ == "__main__":
    main()

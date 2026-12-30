# Copyright 2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
"""Apply the seat data in a "[seat-update]" issue body to docs/seats.json and docs/index.html.

Used by .github/workflows/seat-update.yml. Two body formats are accepted:

  version 2  {"version":2,"asOfText","asOf","sessions":[{"key","et","b","cap","n"}],"classRoles"}
             The full schedule with seat counts; it replaces seats.json.
  version 1  {"asOfText","asOf","taken":[{"key","n"}]}
             Counts only; the schedule already in seats.json (or index.html) is kept.

A key is "ScenarioName|yyyy-MM-dd|HH:mm|RoomNumber". One bad entry is reported and skipped; it never
blocks the rest of the update. Local test: python applySeatUpdate.py --body-file body.md --root <repo>
"""
import argparse
import json
import os
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

KEY_RE = re.compile(r"[^|]+\|\d{4}-\d\d-\d\d\|\d\d:\d\d\|\w+")
TIME_RE = re.compile(r"\d\d:\d\d")
DATA_RE = re.compile(r"(const DATA = )(\{.*?\})(;\r?\n)", re.S)
MAX_SEATS = 1000


class Rejected(Exception):
    """The issue body cannot be applied at all."""


def dumps(value) -> str:
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def page_key(s: dict) -> str:
    return "|".join([s["sc"], s["d"], s["st"], s["rnum"]])


def whole(value) -> int | None:
    """A whole number from 0 to MAX_SEATS (Power Automate may send 5.0 or "5"), else None."""
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return int(number) if number.is_integer() and 0 <= number <= MAX_SEATS else None


def when(text) -> datetime | None:
    try:
        parsed = datetime.fromisoformat(str(text).replace("Z", "+00:00"))
    except ValueError:
        return None
    return parsed if parsed.tzinfo else parsed.replace(tzinfo=timezone.utc)


def extract(body: str) -> dict:
    match = re.search(r"```json\s*(\{.*\})\s*```", body or "", re.S)
    if not match:
        raise Rejected("No ```json block found in the issue body.")
    try:
        return json.loads(match.group(1))
    except json.JSONDecodeError as error:
        raise Rejected(f"The JSON block is not valid JSON: {error}") from error


def role_map(value) -> dict[str, list[str]]:
    """Accept {"class": [roles]} or the flow's [{"c": "class", "r": "role|role"}]."""
    if isinstance(value, list):
        value = {x.get("c"): str(x.get("r") or "").split("|") for x in value if isinstance(x, dict)}
    if not isinstance(value, dict):
        return {}
    result = {}
    for name, roles in value.items():
        clean = sorted({r.strip() for r in roles or [] if isinstance(r, str) and r.strip()}, key=str.lower)
        if name and clean:
            result[name] = clean
    return result


def full_schedule(data: dict, known: int, warnings: list[str]) -> dict[str, dict]:
    sessions: dict[str, dict] = {}
    for entry in data["sessions"]:
        entry = entry if isinstance(entry, dict) else {}
        key, cap, taken = entry.get("key"), whole(entry.get("cap")), whole(entry.get("n"))
        end = str(entry.get("et", ""))[:5]
        if not (isinstance(key, str) and KEY_RE.fullmatch(key)) or cap is None or taken is None or not TIME_RE.fullmatch(end):
            warnings.append(f"Skipped an invalid session entry: `{dumps(entry)[:200]}`")
            continue
        if key in sessions:
            warnings.append(f"`{key}` is listed twice (role rows disagree on capacity or end time); kept the larger capacity.")
            if sessions[key]["cap"] >= cap:
                continue
        sessions[key] = {"key": key, "et": end, "b": whole(entry.get("b")) or 0, "cap": cap, "n": taken}
    if len(sessions) < known / 2:
        raise Rejected(f"Only {len(sessions)} valid sessions received but {known} are published; refusing to shrink the schedule.")
    return sessions


def counts_only(data: dict, sessions: dict[str, dict], warnings: list[str]) -> None:
    if not isinstance(data.get("taken"), list):
        raise Rejected('The JSON block has neither a "sessions" list nor a "taken" list.')
    for session in sessions.values():
        session["n"] = 0
    matched = 0
    for entry in data["taken"]:
        entry = entry if isinstance(entry, dict) else {}
        key, taken = str(entry.get("key", "")), whole(entry.get("n"))
        if taken is None:
            warnings.append(f"Skipped `{key}`: bad count {entry.get('n')!r}.")
            continue
        target = key
        if key not in sessions:
            # Same class, day and room at another time: a booking saved in the device's time zone.
            parts = key.split("|")
            near = [k for k in sessions if len(parts) == 4 and k.split("|")[:2] + k.split("|")[3:] == parts[:2] + parts[3:]]
            if len(near) != 1:
                warnings.append(f"Skipped {taken} registration(s) for `{key}`: there is no such session in the schedule.")
                continue
            target = near[0]
            warnings.append(f"Counted {taken} registration(s) for `{key}` under `{target}` (reservation saved with a shifted time).")
        sessions[target]["n"] += taken
        matched += 1
    if data["taken"] and matched < len(data["taken"]) / 2:
        raise Rejected(f"Only {matched} of {len(data['taken'])} counts match the published schedule.")


def apply(body: str, root: Path) -> tuple[str, list[str]]:
    """Update the files under root/docs. Returns a one-line summary and the warnings."""
    html_path, seats_path = root / "docs" / "index.html", root / "docs" / "seats.json"
    data = extract(body)
    html = html_path.read_bytes().decode("utf-8")
    match = DATA_RE.search(html)
    if not match:
        raise Rejected("docs/index.html has no embedded DATA block.")
    page = json.loads(match.group(2))
    try:
        previous = json.loads(seats_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        previous = {}

    incoming_time, previous_time = when(data.get("asOf")), when(previous.get("asOf"))
    if incoming_time and previous_time and incoming_time < previous_time:
        return f"Skipped: this update ({data.get('asOf')}) is older than the published data ({previous.get('asOf')}).", []

    warnings: list[str] = []
    roles = role_map(previous.get("classRoles"))
    if previous.get("version") == 2 and previous.get("sessions"):
        sessions = {s["key"]: dict(s) for s in previous["sessions"]}
    else:
        sessions = {page_key(s): {"key": page_key(s), "et": s["et"], "b": whole(s.get("bnum")) or 0,
                                  "cap": s["cap"], "n": 0} for s in page["sessions"]}
    if isinstance(data.get("sessions"), list):
        sessions = full_schedule(data, len(sessions), warnings)
        roles.update(role_map(data.get("classRoles")))
    else:
        counts_only(data, sessions, warnings)

    listed = sorted(sessions.values(), key=lambda s: s["key"])
    total = sum(s["n"] for s in listed)
    as_of_text = str(data.get("asOfText", ""))[:60]
    seats = {"version": 2, "asOfText": as_of_text, "asOf": str(data.get("asOf", ""))[:40], "activeRegistrations": total,
             "sessions": listed, "classRoles": {k: roles[k] for k in sorted(roles)},
             "taken": [{"key": s["key"], "n": s["n"]} for s in listed if s["n"]]}
    seats_path.write_bytes(dumps(seats).encode("utf-8"))

    # The copy inside the page is the fallback when seats.json cannot be loaded; rewrite it only when a number changes.
    changed = False
    for s in page["sessions"]:
        live = sessions.get(page_key(s))
        if live and (s.get("taken"), s.get("cap")) != (live["n"], live["cap"]):
            s["taken"], s["cap"], changed = live["n"], live["cap"], True
    if changed:
        page["meta"]["seatsAsOf"] = as_of_text
        payload = dumps(page).replace("</", "<\\/")
        html_path.write_bytes((html[:match.start(2)] + payload + html[match.end(2):]).encode("utf-8"))

    full = sum(1 for s in listed if s["n"] >= s["cap"])
    return f"{len(listed)} sessions, {total} active registrations, {full} full (as of {as_of_text}).", warnings


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--body-file", help="Read the issue body from a file instead of the GitHub event (EVENT_PATH).")
    ap.add_argument("--root", default=".", help="Repository root (default: current folder).")
    ap.add_argument("--report", help="Write the summary and warnings to this markdown file.")
    args = ap.parse_args()
    if args.body_file:
        body = Path(args.body_file).read_text(encoding="utf-8-sig")
    else:
        body = json.loads(Path(os.environ["EVENT_PATH"]).read_text(encoding="utf-8"))["issue"]["body"]
    failed, warnings = False, []
    try:
        summary, warnings = apply(body, Path(args.root))
    except Rejected as error:
        summary, failed = f"Seat update rejected: {error}", True
    report = summary
    if warnings:
        report += f"\n\n**{len(warnings)} warning(s):**\n" + "\n".join(f"- {w}" for w in warnings[:40])
    print(report)
    if args.report:
        Path(args.report).write_text(report + "\n", encoding="utf-8")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()

# Copyright 2026-12-23 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

import argparse
import json
import re
from pathlib import Path


def catalog_key(session):
    return "|".join(
        str(session[field]) for field in ("sc", "d", "st", "rnum")
    )


def normalize_taken(taken, sessions):
    if not isinstance(taken, list):
        raise SystemExit("taken must be a list")

    capacities = {}
    sessions_by_class_date_room = {}
    for session in sessions:
        key = catalog_key(session)
        if key in capacities:
            raise SystemExit(f"Duplicate session in catalog: {key!r}")
        capacities[key] = session["cap"]
        base = (session["sc"], session["d"], str(session["rnum"]))
        sessions_by_class_date_room.setdefault(base, []).append(key)

    totals = {}
    raw_keys = set()
    normalized = []
    for item in taken:
        if not isinstance(item, dict):
            raise SystemExit(f"Bad taken entry: {item!r}")
        key, count = item.get("key"), item.get("n")
        if not isinstance(key, str):
            raise SystemExit(f"Session key must be a string: {key!r}")
        if key in raw_keys:
            raise SystemExit(f"Duplicate key: {key!r}")
        raw_keys.add(key)
        if not isinstance(count, int) or isinstance(count, bool) or count < 0:
            raise SystemExit(f"Bad count for {key!r}: {count!r}")

        canonical = key
        if canonical not in capacities:
            parts = key.rsplit("|", 3)
            candidates = []
            if len(parts) == 4:
                base = (parts[0], parts[1], parts[3])
                candidates = sessions_by_class_date_room.get(base, [])
            if len(candidates) != 1:
                reason = (
                    "no matching session"
                    if not candidates
                    else "multiple matching sessions"
                )
                raise SystemExit(f"Unknown session key ({reason}): {key!r}")
            canonical = candidates[0]
            normalized.append((key, canonical))

        totals[canonical] = totals.get(canonical, 0) + count

    clean = []
    for key, count in totals.items():
        if count > capacities[key]:
            raise SystemExit(
                f"Bad combined count for {key!r}: {count!r} exceeds capacity {capacities[key]!r}"
            )
        clean.append({"key": key, "n": count})
    return sorted(clean, key=lambda item: item["key"]), normalized


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("event_path", type=Path)
    parser.add_argument("--root", type=Path, default=Path.cwd())
    args = parser.parse_args()

    event = json.loads(args.event_path.read_text(encoding="utf-8"))
    body = event["issue"]["body"] or ""
    match = re.search(r"```json\s*(\{.*?\})\s*```", body, re.S)
    if not match:
        raise SystemExit("No JSON block found in issue body")
    data = json.loads(match.group(1))

    html = (args.root / "docs/index.html").read_text(encoding="utf-8")
    data_match = re.search(r"const DATA = (\{.*?\});\r?\n", html, re.S)
    if not data_match:
        raise SystemExit("Could not find the session catalog in docs/index.html")
    sessions = json.loads(data_match.group(1))["sessions"]
    clean, normalized = normalize_taken(data.get("taken"), sessions)
    for source, target in normalized:
        print(f"Normalized stale session key {source!r} to {target!r}")

    output = {
        "asOfText": str(data.get("asOfText", ""))[:60],
        "asOf": str(data.get("asOf", ""))[:40],
        "taken": clean,
    }
    output_path = args.root / "docs/seats.json"
    output_path.write_text(
        json.dumps(output, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print(f"docs/seats.json written: {len(clean)} sessions with registrations")


if __name__ == "__main__":
    main()

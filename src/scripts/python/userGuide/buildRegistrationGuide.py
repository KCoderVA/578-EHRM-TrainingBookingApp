#   Copyright 2026-12-11 Coder, Kyle J. (github.com/KCoderVA)
#
#   Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License. You may obtain a copy of the License at
#
#       http://www.apache.org/licenses/LICENSE-2.0
#
#   Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the License for the specific language governing permissions and limitations under the License.
"""Build the illustrated Learning Lab registration user guide from one set of step data.

Outputs (all regenerated on every run):
  docs/userGuides/images/*.png                          web-sized screenshot copies (served by GitHub Pages)
  docs/userGuides/<ver>_learningLabRegistrationGuide.md  repo-browsable guide
  docs/userGuides/index.html                            the same guide as a GitHub Pages web page
  tmp/userGuide/helpStepsItems.txt                      Power Fx Items for galHelpSteps (ReleaseNotes screen)
  tmp/userGuide/helpBodyHtmlText.txt                    Power Fx HtmlText for htmlHelpBody (ReleaseNotes screen)

Step text uses a tiny markup: **bold**, [[Button label]] and [link text](url). Never use a
double-quote character in step text; Power Fx string literals cannot contain one unescaped.

Usage (from anywhere inside the repo):
    python buildRegistrationGuide.py
    python buildRegistrationGuide.py --version v1.8.33 --max-width 1200

Pillow is optional; without it the screenshots are copied at full size.
"""
from __future__ import annotations

import argparse
import html
import re
import shutil
import sys
from pathlib import Path

GUIDE_VERSION = "v1.8.33"
SOURCE_IMAGES = r"assets\images\screenshots\v1.8.33_registrationGuide"
OUT_DIR = r"docs\userGuides"
TMP_DIR = r"tmp\userGuide"
PAGES_BASE = "https://kcoderva.github.io/578-EHRM-TrainingBookingApp/"
SCHEDULE_URL = PAGES_BASE
GUIDE_URL = PAGES_BASE + "userGuides/"
HELP_EMAIL = "VHAHINInformaticsTrainingAndSupport@va.gov"
HELP_PHONE = "(708) 202-2777"

# Each step: short gallery label, title, lead sentence, bullet list, screenshots (file stem, caption).
STEPS = [
    dict(short="Pick your role", title="Open the schedule page and pick your role",
         lead="Open the [Learning Lab class schedule page](" + SCHEDULE_URL + ") in any browser. A window asks for your EHRM role first.",
         bullets=["Type part of your role name (for example Nurse, Pharmacist, or Scheduler) and select it from the list.",
                  "You will only see the classes offered to that role. Your role then shows at the top of the page; select it any time to change it.",
                  "Not sure of your role? Select [[Show all sessions]] to browse everything first.",
                  "Changing your role clears your pending list, because classes are tied to a role."],
         images=[("step01_pickYourRole", "The role window that opens with the schedule page.")]),
    dict(short="Browse the schedule", title="Browse and filter the class schedule",
         lead="Classes are laid out as a week calendar, one column per weekday, with the time, class name, length, and room on every card.",
         bullets=["Use **Search**, **Date**, **Location**, **Time of day**, and **Sort by** along the top, or [[More filters]] for a calendar, class checklist, rooms, and class length.",
                  "Two-day classes show **Day 1** and **Day 2** cards. You sign up through Day 1 and both days are added for you.",
                  "Select [[Phone view]] on a small screen. Your pending list count is always shown in the [[My pending list]] button."],
         images=[("step02_browseSchedule", "The week calendar with filters, your role, and the pending list button.")]),
    dict(short="Read class details", title="Open a class to read the details",
         lead="Select any class card to open its details window.",
         bullets=["Read the class description, the workflows it covers, the room, and the open seats.",
                  "If the class is offered on more than one date, choose the date you want.",
                  "Select [[Add this session to my pending list]]. Nothing is booked yet."],
         images=[("step03_classDetails", "The class details window with the Add to my pending list button.")]),
    dict(short="Send your pending list", title="Review your pending list and send it",
         lead="Your pending list holds up to **6 sessions** at a time. A two-day class uses 2 spots.",
         bullets=["Open [[My pending list]] to review your picks or remove any of them.",
                  "The page warns you about overlapping sessions and keeps only one date per class.",
                  "Your list is saved in this browser, so you can come back later on the same computer.",
                  "Select [[Submit Registration Requests]]. The EHRM Training App opens in a new tab with your role and sessions filled in. Sign in with your VA account if asked."],
         images=[("step04_pendingList", "The pending list with a two-day class and the Submit Registration Requests button.")]),
    dict(short="Agree to requirements", title="Agree to the Learning Lab requirements",
         lead="The Training App first shows the Learning Lab requirements while your sessions load in the background.",
         bullets=["Read the requirements, especially the EHRM Sandbox access requirement.",
                  "Select [[I agree to the requirements]] to continue. The screen finishes loading a moment later."],
         images=[("step05_appAgreement", "The requirements window inside the Training App.")]),
    dict(short="Review your sessions", title="Review your sessions in the app",
         lead="The **Learning Lab Registration** screen shows one card per session and how many are ready to register.",
         bullets=["Each card shows the class, date, time, length, room, open seats, and a short description.",
                  "A card marked in red cannot be booked (full, inactive, or no longer on the schedule) and will be skipped.",
                  "Select [[Remove]] to drop a session. For a two-day class, [[Remove all days]] drops both days together.",
                  "Check the **Employee/Student** and **Manager/Supervisor** buttons at the top before you submit."],
         images=[("step06_appReviewSessions", "Session cards, the student and manager buttons, and the SUBMIT button.")]),
    dict(short="Change student or manager", title="Change the student or the manager (optional)",
         lead="Registering for a staff member you support, or is the wrong manager shown? Select the **Employee/Student** or **Manager/Supervisor** button.",
         bullets=["A people picker opens. Type at least 3 letters of a name or email address.",
                  "Select [[Select]] next to the right person.",
                  "Changing the student also looks up that person's manager automatically. You can still change the manager yourself."],
         images=[("step07a_peoplePicker", "The people picker before searching."),
                 ("step07b_peoplePickerResults", "Search results with a Select button for each person.")]),
    dict(short="Submit and confirm", title="Submit your registration requests",
         lead="Select [[SUBMIT registration request(s)]]. A confirmation screen shows the result for every session.",
         bullets=["**Success:** each class is saved with a request number, the seat is taken off the schedule, and the class is added to the student's Outlook calendar.",
                  "**Some sessions failed?** The screen lists which ones and why (for example, the class filled up). Pick a different date from the schedule page.",
                  "Use [[Register for more classes!]], [[View Current Registrations]], or [[Go Home]] to continue."],
         images=[("step08_appSuccess", "The confirmation screen with a request number for each session.")]),
    dict(short="Teams confirmation", title="Teams confirmation message",
         lead="A Microsoft Teams message from the training chatbot confirms each class.",
         bullets=["It repeats the class, date, time, and room.",
                  "It lists the two prerequisites: **Step 1** complete TMS course **4686318** (EHRM Sandbox Login and Orientation Video), and **Step 2** log in to the Sandbox to confirm your access."],
         images=[("step09_teamsConfirmation", "The Teams confirmation card.")]),
    dict(short="Calendar invitation", title="Calendar invitation and confirmation",
         lead="A **REGISTRATION CONFIRMED** calendar invitation is added to the student's Outlook calendar.",
         bullets=["It shows the critical Sandbox prerequisites, the event details, and your **Registration ID** number.",
                  "Keep the invitation. It is your record of the class, and the Registration ID helps the training team find your request."],
         images=[("step11_calendarInvite", "The calendar invitation with prerequisites, event details, and contacts.")]),
    dict(short="One-week reminder", title="One-week reminder email",
         lead="One week before each class, the student receives a reminder email. The manager is copied.",
         bullets=["It repeats the event details.",
                  "It asks you to confirm your Sandbox access now. If you still cannot log in, contact the VA EHRM Sandbox team right away."],
         images=[("step10_oneWeekReminderEmail", "The one-week reminder email.")]),
    dict(short="View or cancel classes", title="View or cancel your classes",
         lead="Open the Training App and select **Items** on the menu bar (or [[View Current Registrations]]) to open **My Reservations**.",
         bullets=["**Upcoming** lists your future classes; **Previous** lists past ones.",
                  "Select [[View This]] to see the details of a class.",
                  "Select [[Cancel This]] if you can no longer attend. Your seat goes back on the schedule for someone else. For a two-day class, cancel each day."],
         images=[("step12_myReservations", "My Reservations with View This and Cancel This buttons.")]),
]

HELP_ITEMS = [
    "Clinical Informatics help line: **" + HELP_PHONE + "**",
    "Email: [" + HELP_EMAIL + "](mailto:" + HELP_EMAIL + ")",
    "[Hines EHRM SharePoint site](https://dvagov.sharepoint.com/sites/HinesEHRM)",
    "Cannot sign in to the Sandbox? Email the national [VA EHRM Sandbox team](mailto:VAEHRMSandbox@va.gov).",
]
FAQ = [
    ("Is my class booked as soon as I add it to my pending list?",
     "No. Nothing is registered until you select [[SUBMIT registration request(s)]] in the Training App."),
    ("How many sessions can I request at once?",
     "Up to 6. A two-day class counts as 2. Submit, then come back for more."),
    ("Can I register someone else?",
     "Yes. On the registration screen, select the **Employee/Student** button and pick that person. Their manager is filled in automatically."),
    ("Why was one of my sessions skipped?",
     "The class filled up, was made inactive, or changed on the schedule after you picked it. Pick another date from the schedule page."),
    ("Can I still book inside the app?",
     "Yes. On the Training App **Home** screen, select **+ NEW** to book one class at a time."),
]


def find_repo_root(start: Path) -> Path:
    for p in [start, *start.parents]:
        if (p / "VERSION").is_file() and (p / ".git").exists():
            return p
    sys.exit("Could not find the repo root (a folder containing VERSION and .git).")


BTN_RE = re.compile(r"\[\[(.+?)\]\]")
BOLD_RE = re.compile(r"\*\*(.+?)\*\*")
LINK_RE = re.compile(r"\[([^\[\]]+?)\]\(([^)\s]+)\)")


def to_md(text: str) -> str:
    return BTN_RE.sub(lambda m: "**" + m.group(1) + "**", text)


def to_html(text: str) -> str:
    out = html.escape(text, quote=False)
    out = BTN_RE.sub(lambda m: "<span class='btn'>" + m.group(1) + "</span>", out)
    out = BOLD_RE.sub(r"<b>\1</b>", out)
    return LINK_RE.sub(lambda m: "<a href='" + m.group(2) + "' target='_blank'>" + m.group(1) + "</a>", out)


def image_name(stem: str, version: str) -> str:
    return f"{version}_{stem}.png"


def copy_images(src: Path, dst: Path, version: str, max_width: int) -> None:
    dst.mkdir(parents=True, exist_ok=True)
    for old in dst.glob("*.png"):
        old.unlink()
    try:
        from PIL import Image
    except ImportError:
        Image = None
    for step in STEPS:
        for stem, _ in step["images"]:
            name = image_name(stem, version)
            source = src / name
            if not source.is_file():
                sys.exit(f"Missing screenshot: {source}")
            if Image is None:
                shutil.copyfile(source, dst / name)
                continue
            with Image.open(source) as im:
                im = im.convert("RGB")
                if im.width > max_width:
                    im = im.resize((max_width, round(im.height * max_width / im.width)), Image.LANCZOS)
                im.save(dst / name, optimize=True)


def build_md(version: str) -> str:
    lines = [
        "<!--",
        "   Copyright 2026-12-11 Coder, Kyle J. (github.com/KCoderVA)",
        "",
        "   Licensed under the Apache License, Version 2.0 (the \"License\"); you may not use this file except in compliance with the License. You may obtain a copy of the License at",
        "",
        "       http://www.apache.org/licenses/LICENSE-2.0",
        "",
        "   Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an \"AS IS\" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the License for the specific language governing permissions and limitations under the License.",
        "",
        "   GENERATED by src/scripts/python/userGuide/buildRegistrationGuide.py. Edit the script, not this file.",
        "-->",
        "",
        "# EHRM Learning Lab Registration - User Guide",
        "",
        f"How to find, request, and manage EHRM Learning Lab classes at the Edward Hines Jr. VA Hospital. Guide version **{version}**. A web version is published at <{GUIDE_URL}>.",
        "",
        "**At a glance:** pick your role on the [class schedule page](" + SCHEDULE_URL + "), add up to 6 sessions to your pending list, send them to the EHRM Training App, review, and select **SUBMIT**. You then get a Teams message, a calendar invitation, and a reminder one week before class.",
        "",
        "## Contents",
        "",
    ]
    for i, s in enumerate(STEPS, 1):
        anchor = re.sub(r"[^a-z0-9 -]", "", f"step {i} {s['title']}".lower()).replace(" ", "-")
        lines.append(f"{i}. [{s['title']}](#{anchor})")
    lines += ["", "- [Frequently asked questions](#frequently-asked-questions)", "- [Getting help](#getting-help)", ""]
    for i, s in enumerate(STEPS, 1):
        lines += [f"## Step {i}: {s['title']}", "", to_md(s["lead"]), ""]
        lines += ["- " + to_md(b) for b in s["bullets"]]
        lines.append("")
        for stem, caption in s["images"]:
            lines += [f"![{caption}](images/{image_name(stem, version)})", "", f"*{caption}*", ""]
    lines += ["## Frequently asked questions", ""]
    for q, a in FAQ:
        lines += [f"**{q}**", "", to_md(a), ""]
    lines += ["## Getting help", ""]
    lines += ["- " + to_md(h) for h in HELP_ITEMS]
    lines += ["", "---", "", "EHRM Training & Booking App - Edward Hines Jr. VA Hospital (Station 578) - VISN 12", ""]
    return "\n".join(lines)


PAGE_CSS = """
:root{--navy:#10253f;--blue:#005ea2;--purple:#874eb5;--line:#d9e2ec;--bg:#f4f6fa}
*{box-sizing:border-box}
body{margin:0;font-family:'Segoe UI',Arial,sans-serif;color:#1b1b1b;background:var(--bg);line-height:1.55}
header{background:var(--navy);color:#fff;padding:28px 24px;border-bottom:4px solid #f2b900}
header h1{margin:0 0 6px;font-size:28px}header p{margin:0;opacity:.9}
header a.cta{display:inline-block;margin-top:14px;background:#fff;color:var(--navy);padding:8px 16px;border-radius:6px;font-weight:600;text-decoration:none}
.wrap{display:flex;gap:24px;max-width:1240px;margin:0 auto;padding:24px}
nav{flex:0 0 250px;position:sticky;top:16px;align-self:flex-start;background:#fff;border:1px solid var(--line);border-radius:10px;padding:12px}
nav a{display:block;padding:6px 8px;border-radius:6px;color:var(--navy);text-decoration:none;font-size:14px}
nav a:hover{background:#eaf1fb}
main{flex:1;min-width:0}
section{background:#fff;border:1px solid var(--line);border-radius:12px;padding:20px 24px;margin-bottom:20px}
.kick{color:var(--purple);font-size:12px;font-weight:700;letter-spacing:.06em;text-transform:uppercase;margin:0}
h2{color:var(--navy);margin:2px 0 8px;font-size:22px}
p.lead{font-size:16px;margin:0 0 10px}
li{margin:4px 0}
figure{margin:14px 0 4px;text-align:center}
figure img{max-width:100%;border:1px solid var(--line);border-radius:8px;box-shadow:0 2px 8px rgba(16,37,63,.12)}
figcaption{color:#5b616b;font-size:13px;margin-top:6px}
.btn{display:inline-block;background:var(--blue);color:#fff;border-radius:6px;padding:1px 9px;font-size:13px;font-weight:600}
a{color:var(--blue)}
dt{font-weight:700;color:var(--navy);margin-top:10px}dd{margin:2px 0 0}
footer{text-align:center;color:#5b616b;font-size:13px;padding:8px 0 28px}
@media (max-width:820px){.wrap{flex-direction:column;padding:12px}nav{position:static;flex:none}}
"""


def build_html(version: str) -> str:
    nav = "".join(f"<a href='#step{i}'>{i}. {html.escape(s['short'])}</a>" for i, s in enumerate(STEPS, 1))
    nav += "<a href='#faq'>Questions</a><a href='#help'>Getting help</a>"
    body = []
    for i, s in enumerate(STEPS, 1):
        figs = "".join(
            f"<figure><img src='images/{image_name(stem, version)}' alt='{html.escape(c)}' loading='lazy'>"
            f"<figcaption>{html.escape(c)}</figcaption></figure>" for stem, c in s["images"])
        items = "".join(f"<li>{to_html(b)}</li>" for b in s["bullets"])
        body.append(f"<section id='step{i}'><p class='kick'>Step {i} of {len(STEPS)}</p><h2>{html.escape(s['title'])}</h2>"
                    f"<p class='lead'>{to_html(s['lead'])}</p><ul>{items}</ul>{figs}</section>")
    faq = "".join(f"<dt>{html.escape(q)}</dt><dd>{to_html(a)}</dd>" for q, a in FAQ)
    body.append(f"<section id='faq'><h2>Frequently asked questions</h2><dl>{faq}</dl></section>")
    helps = "".join(f"<li>{to_html(h)}</li>" for h in HELP_ITEMS)
    body.append(f"<section id='help'><h2>Getting help</h2><ul>{helps}</ul></section>")
    return f"""<!DOCTYPE html>
<!--
   Copyright 2026-12-11 Coder, Kyle J. (github.com/KCoderVA)
   Licensed under the Apache License, Version 2.0: http://www.apache.org/licenses/LICENSE-2.0
   GENERATED by src/scripts/python/userGuide/buildRegistrationGuide.py. Edit the script, not this file.
-->
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>EHRM Learning Lab Registration - User Guide</title><style>{PAGE_CSS}</style></head>
<body><header><h1>EHRM Learning Lab Registration - User Guide</h1>
<p>Edward Hines Jr. VA Hospital &middot; how to find, request, and manage Learning Lab classes &middot; guide {version}</p>
<a class="cta" href="{SCHEDULE_URL}">Open the class schedule page</a></header>
<div class="wrap"><nav>{nav}</nav><main>{''.join(body)}</main></div>
<footer>EHRM Training &amp; Booking App &middot; Edward Hines Jr. VA Hospital (Station 578) &middot; VISN 12</footer>
</body></html>
"""


APP_CSS = ("<style>.hg{font-family:'Segoe UI',Arial,sans-serif;color:#1b1b1b;font-size:14px;line-height:1.5;padding:4px 10px;}"
           ".hg .kick{color:#874eb5;font-size:12px;font-weight:bold;letter-spacing:.06em;text-transform:uppercase;margin:0;}"
           ".hg h2{color:#10253f;font-size:22px;margin:2px 0 6px 0;}.hg p.lead{color:#3d3d3d;font-size:15px;margin:0 0 10px 0;}"
           ".hg ul{margin:4px 0 10px 0;padding-left:22px;}.hg li{margin:4px 0;}"
           ".hg .btn{display:inline-block;background:#005ea2;color:#ffffff;border-radius:6px;padding:1px 9px;font-size:13px;font-weight:600;}"
           ".hg .shot{text-align:center;margin:8px 0;}.hg .shot img{max-width:100%;border:1px solid #d9e2ec;border-radius:8px;}"
           ".hg .cap{color:#5b616b;font-size:12px;}.hg .box{background:#f4f8fc;border-left:4px solid #005ea2;border-radius:6px;padding:10px 14px;margin:0 0 10px 0;}"
           ".hg .tip{background:#fff8e6;border-left:4px solid #e0a000;border-radius:6px;padding:8px 14px;margin:8px 0;}"
           ".hg a{color:#005ea2;font-weight:600;}.hg .foot{color:#6b6b6b;font-size:12px;margin-top:12px;}</style>")


def build_app_pages(version: str) -> list[tuple[str, str]]:
    """(gallery label, HtmlText body) for every in-app tutorial page: welcome, the steps, then help."""
    total = len(STEPS) + 2
    img_base = GUIDE_URL + "images/"
    pages = [("Welcome", (
        f"<p class='kick'>Step 1 of {total}</p><h2>Welcome to the EHRM Learning Lab Training App</h2>"
        "<p class='lead'>This guide walks you through signing up for Learning Lab classes, from the class schedule page to your calendar invitation. Use <b>Next</b> or pick a step on the left.</p>"
        "<div class='box'><b>The short version</b><ul><li>Pick your role on the class schedule page.</li><li>Add up to <b>6 sessions</b> to your pending list.</li>"
        "<li>Select <span class='btn'>Submit Registration Requests</span>, agree to the requirements, review, and select <span class='btn'>SUBMIT</span>.</li>"
        "<li>Watch for a Teams message, a calendar invitation, and a reminder one week before class.</li></ul></div>"
        f"<div class='tip'><b>Before you start:</b> you need EHRM Sandbox access to attend. Complete TMS course 4686318 at least four weeks before your class. The full illustrated guide is also on the web: <a href='{GUIDE_URL}' target='_blank'>{GUIDE_URL}</a></div>"))]
    for i, s in enumerate(STEPS, 2):
        shots = "".join(f"<div class='shot'><img src='{img_base}{image_name(stem, version)}' alt='{html.escape(c)}'><br><span class='cap'>{html.escape(c)}</span></div>"
                        for stem, c in s["images"])
        items = "".join(f"<li>{to_html(b)}</li>" for b in s["bullets"])
        pages.append((s["short"], f"<p class='kick'>Step {i} of {total}</p><h2>{html.escape(s['title'])}</h2>"
                                  f"<p class='lead'>{to_html(s['lead'])}</p><ul>{items}</ul>{shots}"))
    faq = "".join(f"<li><b>{html.escape(q)}</b><br>{to_html(a)}</li>" for q, a in FAQ)
    helps = "".join(f"<li>{to_html(h)}</li>" for h in HELP_ITEMS)
    pages.append(("Questions and help", (
        f"<p class='kick'>Step {total} of {total}</p><h2>Questions and getting help</h2>"
        f"<div class='box'><b>Frequently asked questions</b><ul>{faq}</ul></div><div class='box'><b>Need help?</b><ul>{helps}</ul></div>"
        "<p class='foot'>EHRM Training &amp; Booking App &middot; Edward Hines Jr. VA Hospital (Station 578) &middot; VISN 12</p>")))
    for label, body in pages:
        if '"' in label or '"' in body:
            sys.exit(f"Double quote found in in-app step '{label}'; Power Fx strings cannot contain it.")
    return pages


def build_powerfx(pages: list[tuple[str, str]]) -> tuple[str, str]:
    rows = ",\n    ".join(f'{{n: {i}, t: "{label}"}}' for i, (label, _) in enumerate(pages, 1))
    items = "=Table(\n    " + rows + "\n)"
    cases = ",\n        ".join(f'{i}, "{body}"' for i, (_, body) in enumerate(pages, 1))
    htmltext = ('=With(\n    {css: "' + APP_CSS + '"},\n    "<div class=\'hg\'>" & css &\n    Switch(\n        varHelpStep,\n        '
                + cases + '\n    ) & "</div>"\n)')
    return items, htmltext


def write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")
    print(f"  wrote {path}")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--version", default=GUIDE_VERSION, help="Guide version prefix used in file names.")
    ap.add_argument("--images", default=SOURCE_IMAGES, help="Folder of redacted source screenshots.")
    ap.add_argument("--max-width", type=int, default=1200, help="Resize web copies wider than this (pixels).")
    args = ap.parse_args()

    root = find_repo_root(Path(__file__).resolve().parent)
    out = root / OUT_DIR
    copy_images(root / args.images, out / "images", args.version, args.max_width)
    print(f"  copied screenshots to {out / 'images'}")
    write(out / f"{args.version}_learningLabRegistrationGuide.md", build_md(args.version))
    write(out / "index.html", build_html(args.version))
    items, htmltext = build_powerfx(build_app_pages(args.version))
    write(root / TMP_DIR / "helpStepsItems.txt", items)
    write(root / TMP_DIR / "helpBodyHtmlText.txt", htmltext)


if __name__ == "__main__":
    main()

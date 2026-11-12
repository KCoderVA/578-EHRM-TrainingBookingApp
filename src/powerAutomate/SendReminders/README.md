# Power Automate Flows: `SendReminders`

This folder holds **two separate reminder flows**. Flow B is an *additional* flow — it does **not** replace Flow A.

| | **Flow A — class confirmation** | **Flow B — Student 1-Week Reminder** |
|---|---|---|
| Display name | `578EHRMTrainingApp_SendEmailReminder` | `578EHRMTrainingApp_Student1WeekReminder` |
| Component version | v0.2.0 (updated at project v1.0.12) | **v1.4.0** (new at project v1.3.7) |
| Trigger | SharePoint — when an item is created (poll every 5 min) | Recurrence — daily at 07:00 Central |
| Purpose | Tells a trainee they are booked, timed relative to the session | Reminds students whose class starts within the next 7 days to finish the final prerequisite check |
| Delivers | Email (developer records only) + Teams adaptive card | Email (manager CC'd when valid) + Teams adaptive card, then a once-only stamp |
| Source | [`.unpacked/`](.unpacked/) | [`v1.4.0_testImportable-SendEmailReminders/`](v1.4.0_testImportable-SendEmailReminders/) |
| Status | Unchanged | Ships in **test mode** |

## Flow A — Class confirmation (v0.2.0)

**Display name:** `578EHRMTrainingApp_SendEmailReminder` · **Flow GUID:** `ecd1d899-5df4-4795-a98b-f1a1b55ee837`
· **Component version:** v0.2.0 (updated at project v1.0.12)

### Purpose

Notifies a scheduled trainee that they are booked for an EHRM Learning Lab session. As of v1.0.12 the flow
delivers the reminder through **two channels** — a formatted **email** and a **Microsoft Teams adaptive
card** — and it schedules the send relative to the session time.

### Trigger

- **SharePoint — "When an item is created"** (`GetOnNewItems`) on the app's site
  `…/HinesInformatics&AdvancedAnalytics/578_EHRM_TrainingApp` (list GUID `b7c9bc66-7839-49a4-a55d-5e45dd6870d2`).
- **Polling interval: every 5 minutes** (reduced from every 1 minute in the prior version to lower API
  throughput / throttling).

### Logic (high level)

1. `Get_item` — read the full new reservation row.
2. `cmp_MinutesUntilSend` / `cmp_SendTime` — compute when the reminder should go out.
3. `cond_ShouldWait` → `Delay_Until` — hold until the computed send time.
4. `cmp_Style` / `cmp_Greeting` / `cmp_EventDetails` / `cmp_Prereqs` / `cmp_Footer` / `cmp_FullBody` —
   compose the HTML message body.
5. `Delay(5s)` → `Update_item` — mark the row as reminded.
6. **`Post_card_in_a_chat_or_channel`** — post the reminder as a **Teams adaptive card**.
7. **`Condition (CreatedBy = "Kyle.Coder")`** → `Send_an_email_(V2)` — send the email reminder. *(This gate
   is **intentional**: items the developer submits behave differently from live end-user submissions, so
   email reminders are sent only for the developer's own records.)*
8. **`Post_card_in_a_chat_or_channel_1`** — second Teams card post.

### Artifacts (Flow A)

- `.unpacked/` — unpacked flow source (`Microsoft.Flow/flows/ecd1d899…/definition.json`).
- `.zip/v1.0.12_578EHRMTrainingApp_SendEmailReminders_20260821124012.zip` — packaged export *(git-ignored)*.
- The Teams adaptive card is embedded **inline** in the flow definition (there is no separate `adaptiveCards/` folder).

### What changed at v1.0.12 (from v0.12.3)

- **Added Teams delivery** — two `Post_card_in_a_chat_or_channel` actions (adaptive cards).
- **Email send is conditional** on `CreatedBy` — an intentional developer-vs-end-user differentiation (kept by design).
- **Polling reduced** 1 min → 5 min.
- Action order revised so `Update_item` runs before the notifications.

See [`../v1.0.12_differenceAnalysis.md`](../v1.0.12_differenceAnalysis.md) for the full action-by-action diff.

## Flow B — Student 1-Week Reminder (v1.4.0)

**Display name:** `578EHRMTrainingApp_Student1WeekReminder` · **Runtime flow ID:** `f1be2231-a62d-4547-a6f0-60205134e7a3`
(package asset folder `6699ddbf-e92d-40b5-b484-a10cf0bc9cff` in the re-export) · **Component version:** v1.4.0
(new at project v1.3.7)

> **Ships in test mode.** `varTestMode` is exported as `true`: every email and Teams card goes to the maintainer
> and nobody is CC'd. Read *Test mode and go-live* below before switching it live.

### Purpose

Reminds every student whose registered class starts within the **next 7 days** to finish the final prerequisite
check before class (TMS Sandbox course, Oracle provisioning email, sandbox login) — by **email** and a
**Microsoft Teams adaptive card** — and then stamps the reservation so the student is **never reminded twice**.

### Trigger

- **Recurrence — every day at 07:00, time zone `Central Standard Time`.** The Windows time-zone ID follows
  daylight-saving changes automatically.
- A **daily** recurrence is used instead of one long-running instance (or per-item delay) per reservation. A daily
  run catches each reservation the morning it enters the 7-day window, then finishes in seconds; this also avoids
  Power Automate's 30-day single-run cap (at design time, 244 reservations started more than 37 days out).

### Variables

| Variable | Type | Exported value | Used for |
|---|---|---|---|
| `varTestMode` | Boolean | **`true`** | Routes everything to `varTestRecipient` and suppresses the manager CC |
| `varTestRecipient` | String | the maintainer's mailbox | Destination of every email and Teams card in test mode |

### Logic (high level)

1. `Initialize_varTestMode`, `Initialize_varTestRecipient` — set the test switch and recipient.
2. `Get_items` — SharePoint **Get items** on the `Desk Reservations` list (`$top` 5000, pagination 5000).
3. `Filter_array` — keeps a reservation only when **all five** conditions hold:
   1. `Active_choice` is `true` (`coalesce(Active_choice.Value, Active_choice)` compared with the string `'true'`);
   2. `DeskText` is not blank;
   3. `reminderStudent1wPreClass_text` **is blank** (the once-only stamp);
   4. `Check_x0020_Out_x0020_To` ≥ now (the class has not started); and
   5. `Check_x0020_Out_x0020_To` ≤ now + 168 hours (the class starts within 7 days).
4. `Apply_to_each` over the filtered rows, **one at a time** (concurrency 1). For each reservation:
   1. `cmp_CentralClassDate` (`dddd, MMMM d, yyyy`) and `cmp_CentralClassTime` (`h:mm tt`, shown as "start - end")
      convert the class date and time to Central time.
   2. `cmp_ManagerCC` — the manager's address is used **only** if it is non-blank and ends in `@va.gov`.
   3. `cmp_ToRecipient` — `varTestRecipient` in test mode, otherwise the student's email (`studentEmail_text`);
      `cmp_CcRecipient` — empty in test mode.
   4. `cmp_Style`, `cmp_Greeting`, `cmp_EventDetails`, `cmp_Prereqs`, `cmp_Footer` → `cmp_FullBody` — compose the HTML email.
   5. `Send_an_email_(V2)` — send the reminder.
   6. Only if the email **succeeded**, two actions run in parallel: `Post_card_in_a_chat_or_channel` (the Teams card)
      and `Update_item` (the stamp).

> **Column-name gotcha.** In the `Desk Reservations` list the internal column `Check_x0020_Out_x0020_To`
> ("Check Out To") holds the class **start** and `Check_x0020_Out_x0020_From` holds the class **end** — the
> opposite of what the names suggest. The flow filters on the *start* (`…To`) and prints "start - end".

### Email

- **Subject:** `Reminder (1 Week): EHRM Learning Lab - <scenario> on <Central class date>`
- **From:** the shared Clinical Analytics mailbox · **Reply-To:** the Informatics Training & Support mailbox ·
  **Importance:** Normal
- **To / CC:** the student / the student's manager when a valid `@va.gov` address is on file
  (test mode: the maintainer / nobody)
- **Body:** HTML composed from five blocks (style, greeting, event details, prerequisites, footer). The design
  source is [`v1.0.12_composeHTMLReminderEmail.html`](v1.0.12_composeHTMLReminderEmail.html).

### Teams card

Posted by **Flow bot** into a **Chat with Flow bot** with the recipient (`cmp_ToRecipient`) as an Adaptive Card v1.4
flagged as an alert. It contains a fact set (scenario, role, date, time in Central, location, registration ID), a
warning container with the final prerequisite check (TMS Sandbox course, Oracle provisioning email, sandbox login,
and the sandbox-support mailbox and help line), and an **Open the 578 EHRM Training App** button. The card is
embedded inline in the flow definition.

### Once-only stamp

`Update_item` (SharePoint `PatchItem`) writes `reminderStudent1wPreClass_text` =
`Reminder ChatBot Sent:   MM/dd/yyyy @ HH:mm:ss` in **UTC** (zero-padded). The filter only checks that the column is
blank, so the format is cosmetic. The column already exists on the `Desk Reservations` list (it is part of the Canvas
app's data-source definition), so there is **no SharePoint schema change**. If the email fails, no stamp is written,
so the reservation is retried on the next daily run while it is still inside the 7-day window.

### Test mode and go-live

1. **Import** the package: zip the **contents** of `.unpacked/` (so `manifest.json` and `Microsoft.Flow/` sit at the
   zip root) and use **Import Package (Legacy)** in Power Automate (see *Artifacts (Flow B)* below). The importer
   suggests **Update** because the package reuses Flow A's package GUID, so choose **Create as new** for the flow
   so Flow A is not replaced, and confirm the three connections (SharePoint, Office 365 Outlook, Teams) resolved.
2. **Verify the internal column names** in your list: `Check_x0020_Out_x0020_To`, `Check_x0020_Out_x0020_From`,
   `Active_choice`, `DeskText`, `studentEmail_text`, `reminderStudent1wPreClass_text`.
3. Keep `varTestMode = true` and run **Test → Manually**. Everything should arrive at the maintainer's mailbox with
   no CC. Check the Central times and that the stamp is written.
4. **Clear the test stamps.** `Update_item` is **not** gated by test mode, so test runs stamp the real reservations
   they touch. Before going live, blank `reminderStudent1wPreClass_text` on those rows — otherwise the live runs
   skip those students.
5. Set `varTestMode = false`, **Save**, and leave the flow **On** for the daily 7:00 a.m. Central run
   (To = each student, CC = a valid `@va.gov` manager).
6. **Turn the flow Off after the Dec 9, 2026 classes.**

### Artifacts (Flow B)

All under [`v1.4.0_testImportable-SendEmailReminders/`](v1.4.0_testImportable-SendEmailReminders/):

- `.unpacked/` — the **importable** legacy-package source (package label `v1.0.0_578EHRMTrainingApp_Student1WeekReminder`,
  created 2026-10-20). Its internal asset folder reuses Flow A's package GUID (`ecd1d899-…`); the flow it creates is a
  **separate** flow.
- `.unpackedExported/` — the re-export taken after the package was imported (runtime flow `f1be2231-…`, label
  `v1.4.0_578EHRMTrainingApp_Student1WeekReminder`; the designer renamed the trigger to `trigger_Recurrence(Daily)`).
  This is the reference copy of the flow as it runs, with `varTestMode = true`.
- `(test)v1.4.0_578EHRMTrainingApp_SendEmailReminders.json` — a blank skeleton flow (a single `Compose` action) from
  the import-path testing; not a working flow.

Build documentation and design sources in this folder:

- [`v1_tempDraft(v1.4.0_578EHRMTrainingApp_SendEmailReminders).md`](<v1_tempDraft(v1.4.0_578EHRMTrainingApp_SendEmailReminders).md>) — step-by-step build guide.
- [`v2_tempDraft(v1.4.0_578EHRMTrainingApp_SendEmailReminders).md`](<v2_tempDraft(v1.4.0_578EHRMTrainingApp_SendEmailReminders).md>) — consolidated build sheet (filter expressions, Teams card JSON, connection maps, post-import checklist).
- [`v1.0.12_composeHTMLReminderEmail.html`](v1.0.12_composeHTMLReminderEmail.html) — HTML email design source.

Where the drafts and the export differ (for example the stamp timestamp, which the drafts describe in Central time),
the **export is authoritative**. Local-only (git-ignored): the `.zip/` folder holds the packaged import iterations and
the re-export zip.

## Note on environment-specific values
Both definitions contain the source SharePoint site URL, list GUID, mailbox addresses, and Teams recipient/channel
identifiers. Re-point these to your environment before use.

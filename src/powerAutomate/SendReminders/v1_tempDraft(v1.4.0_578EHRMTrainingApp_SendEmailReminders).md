# EHRM Learning Lab — Student 1-Week Pre-Class Reminder Flow

**Trigger model:** one flow, **Recurrence** trigger (daily, live). Test it today on demand with **Test → Manually → Run flow** — that fires the same trigger instantly. Leave it **On** to go live. No duplicate flow needed.

**Why no delays:** a daily run catches each row the morning it enters the 7-day window and hasn't been stamped yet, then exits in seconds. This avoids Power Automate's 30-day single-run cap (244 of your rows start >37 days out and would have failed a single delayed run).

---

## Column name reminder (verify before building)
Most columns were created programmatically and their **internal name = display name** (e.g. `studentEmail_text`, `reservationRoom_text`, `DeskText`, `Active_choice`). The only two with spaces need the encoded internal name:

| Display name | Likely internal name | Role |
|---|---|---|
| Check Out To | `Check_x0020_Out_x0020_To` | **class START** (date/time) |
| Check Out From | `Check_x0020_Out_x0020_From` | **class END** (date/time) |

Confirm each: **List Settings → click the column → read `Field=` in the URL.** Where possible, drag **dynamic content** in the designer instead of hand-typing `item()?['...']`, since the picker always resolves to the correct internal name. In this doc I use `CheckOutTo` / `CheckOutFrom` as shorthand — replace with your verified internal names.

Also confirm the type of **`Active_choice`**: if it's a Yes/No column, compare to boolean `true`; if it's a Choice column, compare to the string `'true'`. Both variants are shown below.

---

## Flow structure (top to bottom)

### 1. Trigger — Recurrence
- Frequency: **Day**, Interval: **1**
- Time zone: **(UTC-06:00) Central Time (US & Canada)**
- At these hours: **7**, At these minutes: **0**
- (Testing today: ignore the schedule, use **Test → Manually**.)

### 2. Initialize variable — `varTestMode`
- Type: **Boolean** — Value: **true**  *(set to `false` to go live)*

### 3. Initialize variable — `varTestRecipient`
- Type: **String** — Value: `Kyle.Coder@va.gov`

### 4. Get items
- Site Address: your Hines Informatics site
- List Name: **Desk Reservations**
- Top Count: **5000**
- **Settings (…) → Pagination: On**, Threshold **5000**  *(critical — the default 100 would miss most of your 900+ rows)*
- *Optional* OData Filter Query to lighten the payload (use only after confirming internal names/indexing; the Filter array in step 5 is the bulletproof version):
  `Active_choice eq 'true'`

### 5. Filter array — eligibility + 7-day window
- From: `outputs('Get_items')?['body/value']`
- Switch to **advanced mode** and paste one of these.

**If `Active_choice` is a Choice column (string):**
```
@and(
  equals(item()?['Active_choice'], 'true'),
  not(equals(coalesce(item()?['DeskText'], ''), '')),
  equals(coalesce(item()?['reminderStudent1wPreClass_text'], ''), ''),
  greaterOrEquals(ticks(item()?['CheckOutTo']), ticks(utcNow())),
  lessOrEquals(ticks(item()?['CheckOutTo']), ticks(addHours(utcNow(), 168)))
)
```
**If `Active_choice` is a Yes/No column (boolean):** replace the first line with `equals(item()?['Active_choice'], true),`

This keeps only: active, non-blank DeskText, not already stamped, class start in the future, and start within the next 168 hours.

### 6. Apply to each
- Select an output: `body('Filter_array')`
- (Concurrency can stay off — daily volume is small.)

Inside the loop:

#### 6a. Compose — `CentralClassDate`
```
@{convertTimeZone(item()?['CheckOutTo'], 'UTC', 'Central Standard Time', 'dddd, MMMM d, yyyy')}
```

#### 6b. Compose — `CentralClassTime`
```
@{convertTimeZone(item()?['CheckOutTo'], 'UTC', 'Central Standard Time', 'h:mm tt')} - @{convertTimeZone(item()?['CheckOutFrom'], 'UTC', 'Central Standard Time', 'h:mm tt')}
```
> `'Central Standard Time'` is the Windows ID that auto-applies CDT/CST, so the **Nov 1, 2026 2:00 a.m. DST rollover** is handled for you — classes before it show CDT, after it show CST, no extra logic.

#### 6c. Compose — `ManagerCC`
```
@{if(and(not(equals(coalesce(item()?['studentManagerEmail_text'], ''), '')), endsWith(toLower(coalesce(item()?['studentManagerEmail_text'], '')), '@va.gov')), item()?['studentManagerEmail_text'], '')}
```
Returns the manager email only if present and a real `@va.gov` address; otherwise empty (student-only send).

#### 6d. Compose — `ToRecipient`
```
@{if(variables('varTestMode'), variables('varTestRecipient'), item()?['studentEmail_text'])}
```

#### 6e. Compose — `CcRecipient`
```
@{if(variables('varTestMode'), '', outputs('ManagerCC'))}
```
*(Test mode suppresses CC so no real manager is emailed during testing.)*

#### 6f. Send an email (V2) — Office 365 Outlook
- To: `outputs('ToRecipient')`
- CC: `outputs('CcRecipient')`
- Subject: `Reminder: Your EHRM Learning Lab is in 1 Week`
- Body: switch the body editor to **`</>` code view** and paste the HTML from the **Email Body** section below.

#### 6g. Post card in a chat or channel (Flow bot — Teams)
- Post as: **Flow bot**
- Post in: **Chat with Flow bot**
- Recipient: `outputs('ToRecipient')`
- Adaptive Card: paste the JSON from the **Teams Adaptive Card** section below.

#### 6h. Update item — stamp on success only
- **Configure run after** (⋯ on this action): check **only “is successful”** for *Send an email (V2)*. This guarantees the stamp is written only when the email actually sent.
- Site Address / List Name: Desk Reservations
- Id: `item()?['ID']`
- **reminderStudent1wPreClass_text:**
```
@{concat('Reminder ChatBot Sent:   ', convertTimeZone(utcNow(), 'UTC', 'Central Standard Time', 'M/d/yyyy @ HH:mm:ss'))}
```
Matches your existing convention exactly, e.g. `Reminder ChatBot Sent:   10/19/2026 @ 17:46:48` (un-padded month/day, 24-hour clock, Central).

---

## Email Body (HTML — paste into Send email V2 code view)
Faithful to your liked template; only the field references and the start/end mapping are updated.

```html
<meta http-equiv="Content-Type" content="text/html; charset=utf-8">
<table style="max-width:1200px;width:100%;margin:0 auto;font-family:Arial,sans-serif;border-collapse:collapse;background-color:#D5FFFF;" border="1" cellspacing="0" cellpadding="0">
  <tr>
    <td style="background-color:#0066cc;padding:15px;text-align:center;">
      <span style="color:#ffffff;font-size:9px;font-weight:bold;letter-spacing:1px;display:inline-block;"> - AN AUTOMATED REMINDER FROM THE EDWARD HINES JR. VA HOSPITAL - </span>
      <h2 style="background-color:#0066cc;color:#ffffff;padding:8px 14px;border-radius:25px;font-size:20px;font-weight:bold;display:inline-block;margin:12px 0 5px 0;">&#9200;&nbsp;&nbsp;REMINDER: Your EHRM Learning Lab is in 1 Week</h2>
      <div style="color:#ffffff;font-size:12px;">
        <a style="color:#cfe8ff;text-decoration:underline;" href="https://www.va.gov/hines-health-care/" target="_blank">Edward Hines Jr. VA Hospital</a>
        &nbsp;|&nbsp;
        <a style="color:#cfe8ff;text-decoration:underline;" href="https://www.va.gov/" target="_blank">U.S. Department of Veterans Affairs</a>
      </div>
    </td>
  </tr>
  <tr><td style="padding:20px 15px 0 15px;">
    <table style="width:100%;background-color:#d4edda;border-left:5px solid #28a745;border-collapse:collapse;" border="0" cellspacing="0" cellpadding="0">
      <tr><td style="padding:15px;">
        <h3 style="color:#155724;margin:0 0 10px 0;font-size:20px;font-weight:bold;">&#128075;&nbsp;&nbsp;Hello @{item()?['studentName_text']}!</h3>
        <p style="color:#155724;margin:0;font-size:15px;line-height:1.6;">This is a friendly reminder that your <strong>578 EHRM Learning Lab</strong> training session is scheduled to begin <strong>one week from today</strong>. Please review the details below and make sure your Sandbox access is ready.</p>
      </td></tr>
    </table>
  </td></tr>
  <tr><td style="padding:20px 15px 0 15px;">
    <table style="width:100%;border:4px solid #0066cc;border-collapse:collapse;background-color:#e7f3ff;" border="0" cellspacing="0" cellpadding="0">
      <tr><td style="background-color:#0066cc;color:#ffffff;padding:10px 12px;font-size:16px;font-weight:bold;">&#128197;&nbsp;&nbsp;Event Details</td></tr>
      <tr><td style="padding:10px;background-color:#ffffff;">
        <table style="width:100%;" border="0" cellspacing="0" cellpadding="6">
          <tr><td style="color:#0066cc;font-size:12px;width:28%;vertical-align:top;">Training Scenario:</td>
              <td style="font-size:16px;color:#333333;"><strong>578 EHRM Learning Lab &#8211; @{item()?['reservationScenario_text']}</strong></td></tr>
          <tr><td style="color:#0066cc;font-size:12px;vertical-align:top;">Training Role:</td>
              <td style="font-size:16px;color:#333333;"><strong>@{item()?['reservationRole_text']}</strong></td></tr>
          <tr><td style="color:#0066cc;font-size:12px;vertical-align:top;">Class Date:</td>
              <td style="font-size:16px;color:#333333;"><strong>@{outputs('CentralClassDate')}</strong></td></tr>
          <tr><td style="color:#0066cc;font-size:12px;vertical-align:top;">Class Time:</td>
              <td style="font-size:16px;color:#333333;"><strong>@{outputs('CentralClassTime')} (Central)</strong></td></tr>
          <tr><td style="color:#0066cc;font-size:12px;vertical-align:top;">Class Location:</td>
              <td style="font-size:16px;color:#333333;"><strong>@{item()?['reservationRoom_text']}, @{item()?['reservationFloor_text']}, @{item()?['reservationBuilding_text']}, @{item()?['reservationDivision_text']}</strong></td></tr>
        </table>
      </td></tr>
    </table>
  </td></tr>
  <tr><td style="padding:20px 15px 0 15px;">
    <table style="width:100%;border:4px solid #155724;border-collapse:collapse;" border="0" cellspacing="0" cellpadding="0">
      <tr><td style="background-color:#155724;color:#ffffff;padding:10px 12px;font-size:18px;font-weight:bold;">&#128680;&nbsp;&nbsp;Final Prerequisite Check</td></tr>
      <tr><td style="padding:10px;background-color:#ffffff;">
        <p style="color:#0D0D0D;margin:0 0 8px 0;font-size:15px;line-height:1.6;">With one week to go, you <b><u>must</u></b> already have working Sandbox access. If you do not, act <b>today</b>:</p>
        <ol style="margin:0;padding-left:18px;font-size:14px;color:#0D0D0D;line-height:1.5;">
          <li>Confirm you completed the TMS <strong>"EHRM Sandbox Login and Orientation Video"</strong> course (NFED #4686318).</li>
          <li>Confirm you received the provisioning email from <strong>VA-Account-Provisioning_US@oracle.com</strong>.</li>
          <li><strong>Log in</strong> to your assigned Sandbox web portal to verify access now &mdash; do not wait for class day.</li>
          <li>If you still cannot log in, contact the <a style="color:#000080;text-decoration:underline;" href="mailto:VAEHRMSandbox@va.gov">VA EHRM Sandbox</a> national team <b>immediately</b>.</li>
        </ol>
      </td></tr>
    </table>
  </td></tr>
  <tr><td style="padding:20px 15px 0 15px;">
    <table style="width:100%;border:4px solid #6c757d;border-collapse:collapse;background-color:#fff9e6;" border="0" cellspacing="0" cellpadding="0">
      <tr><td style="background-color:#6c757d;color:#ffffff;padding:10px 12px;font-size:16px;font-weight:bold;">&#10067;&nbsp;&nbsp;Questions or Need Assistance?</td></tr>
      <tr><td style="padding:15px;background-color:#ffffff;">
        <p style="margin:0 0 10px 0;font-size:14px;color:#333333;">Contact the Edward Hines Jr. VA Hospital's EHRM Team:</p>
        <p style="margin:0 0 6px 0;font-size:14px;color:#333333;">&#128222;&nbsp;&nbsp;Clinical Informatics help line: <a style="color:#000080;text-decoration:underline;" href="tel:+17082022777">(708) 202-2777</a></p>
        <p style="margin:0;font-size:14px;color:#333333;">&#128231;&nbsp;&nbsp;<a style="color:#000080;text-decoration:underline;" href="mailto:VHAHINInformaticsTrainingAndSupport@va.gov">VHAHINInformaticsTrainingAndSupport@va.gov</a></p>
        <p style="margin:12px 0 0 0;font-size:13px;color:#333333;">Keep your Registration ID (<strong><u>@{item()?['ID']}</u></strong>) handy when contacting us.</p>
      </td></tr>
    </table>
  </td></tr>
  <tr><td style="padding:8px;background-color:#1f4e79;border-top:4px solid #e03e2d;text-align:center;">
    <p style="margin:0;color:#ffffff;font-size:12px;"><i>Automated reminder from the Clinical Informatics Team at Edward Hines Jr. VA Hospital. <strong>Please do not reply to this email.</strong></i></p>
  </td></tr>
</table>
```

---

## Teams Adaptive Card (paste into "Post card in a chat or channel")
```json
{
  "type": "AdaptiveCard",
  "$schema": "http://adaptivecards.io/schemas/adaptive-card.json",
  "version": "1.4",
  "body": [
    {
      "type": "Container",
      "style": "emphasis",
      "bleed": true,
      "items": [
        { "type": "TextBlock", "text": "\u23F0 REMINDER: Your EHRM Learning Lab is in 1 Week", "weight": "Bolder", "size": "Medium", "wrap": true, "color": "Accent" }
      ]
    },
    { "type": "TextBlock", "text": "Hello @{item()?['studentName_text']}!", "weight": "Bolder", "size": "Medium", "wrap": true },
    { "type": "TextBlock", "text": "Your 578 EHRM Learning Lab session begins one week from today. Please confirm your Sandbox access is ready.", "wrap": true },
    {
      "type": "FactSet",
      "facts": [
        { "title": "Scenario:", "value": "@{item()?['reservationScenario_text']}" },
        { "title": "Role:", "value": "@{item()?['reservationRole_text']}" },
        { "title": "Date:", "value": "@{outputs('CentralClassDate')}" },
        { "title": "Time:", "value": "@{outputs('CentralClassTime')} (Central)" },
        { "title": "Location:", "value": "@{item()?['reservationRoom_text']}, @{item()?['reservationFloor_text']}, @{item()?['reservationBuilding_text']}, @{item()?['reservationDivision_text']}" },
        { "title": "Registration ID:", "value": "@{item()?['ID']}" }
      ]
    },
    { "type": "TextBlock", "text": "**Prereqs:** complete TMS course NFED #4686318, confirm the Oracle provisioning email, and log in to your Sandbox portal now to verify access. Trouble? Contact VAEHRMSandbox@va.gov or (708) 202-2777.", "wrap": true, "spacing": "Medium" }
  ]
}
```
> Note: the full styled HTML can't render inside a Teams chat message, which is why this is a card. If you'd prefer a plain formatted message instead, I can swap it.

---

## Go-live checklist
1. Keep `varTestMode = true`. Run **Test → Manually**. Confirm the email + Teams card arrive at **Kyle.Coder@va.gov**, Central times/DST look right, and the stamp lands in `reminderStudent1wPreClass_text` on the test rows.
2. Spot-check a few rows: one inside 168h (should send) and one >168h (should be filtered out today).
3. When satisfied, set `varTestMode = false` and **Save**. CC will now route to valid `@va.gov` managers, To routes to each student.
4. Leave the flow **On** — it runs daily at 7:00 a.m. Central and only ever sends once per row (the stamp blocks repeats). Turn it **Off** after your Dec 9 classes.

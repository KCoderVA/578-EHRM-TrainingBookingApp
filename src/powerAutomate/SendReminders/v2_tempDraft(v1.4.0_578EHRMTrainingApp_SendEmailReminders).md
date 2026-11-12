# EHRM Student 1-Week Reminder — Import Package

Four files below. Recreate your original export's exact directory structure and drop these in with the **same filenames/paths**, re-zip, then use Power Automate **Import**.

- `apisMap.json` and `connectionsMap.json` are **reused verbatim** from your export (same connections).
- `manifest.json` is kept identical in shape (keep the same asset folder name your original used).
- `definition.json` is the rebuilt flow.

---

## 1. definition.json

```json
{
  "name": "a1f4c7e2-9b3d-4e6a-8c21-5f0d9e7b2a44",
  "id": "/providers/Microsoft.Flow/flows/a1f4c7e2-9b3d-4e6a-8c21-5f0d9e7b2a44",
  "type": "Microsoft.Flow/flows",
  "properties": {
    "apiId": "/providers/Microsoft.PowerApps/apis/shared_logicflows",
    "displayName": "578EHRMTrainingApp_Student1WeekReminder",
    "definition": {
      "$schema": "https://schema.management.azure.com/providers/Microsoft.Logic/schemas/2016-06-01/workflowdefinition.json#",
      "contentVersion": "1.0.0.0",
      "parameters": {
        "$authentication": { "defaultValue": {}, "type": "SecureObject" },
        "$connections": { "defaultValue": {}, "type": "Object" }
      },
      "triggers": {
        "Recurrence": {
          "recurrence": {
            "frequency": "Day",
            "interval": 1,
            "timeZone": "Central Standard Time",
            "schedule": { "hours": ["7"], "minutes": [0] }
          },
          "type": "Recurrence"
        }
      },
      "actions": {
        "Initialize_varTestMode": {
          "runAfter": {},
          "type": "InitializeVariable",
          "inputs": { "variables": [ { "name": "varTestMode", "type": "boolean", "value": true } ] }
        },
        "Initialize_varTestRecipient": {
          "runAfter": { "Initialize_varTestMode": ["Succeeded"] },
          "type": "InitializeVariable",
          "inputs": { "variables": [ { "name": "varTestRecipient", "type": "string", "value": "Kyle.Coder@va.gov" } ] }
        },
        "Get_items": {
          "runAfter": { "Initialize_varTestRecipient": ["Succeeded"] },
          "type": "OpenApiConnection",
          "runtimeConfiguration": { "paginationPolicy": { "minimumItemCount": 5000 } },
          "inputs": {
            "parameters": {
              "dataset": "https://dvagov.sharepoint.com/sites/HinesInformatics&AdvancedAnalytics/578_EHRM_TrainingApp",
              "table": "b7c9bc66-7839-49a4-a55d-5e45dd6870d2",
              "$top": 5000
            },
            "host": {
              "apiId": "/providers/Microsoft.PowerApps/apis/shared_sharepointonline",
              "connectionName": "shared_sharepointonline",
              "operationId": "GetItems"
            },
            "authentication": "@parameters('$authentication')"
          }
        },
        "Filter_array": {
          "runAfter": { "Get_items": ["Succeeded"] },
          "type": "Query",
          "inputs": {
            "from": "@outputs('Get_items')?['body/value']",
            "where": "@and(equals(coalesce(item()?['Active_choice']?['Value'], item()?['Active_choice']), 'true'), not(equals(coalesce(item()?['DeskText'], ''), '')), equals(coalesce(item()?['reminderStudent1wPreClass_text'], ''), ''), greaterOrEquals(ticks(coalesce(item()?['Check_x0020_Out_x0020_To'], '1900-01-01T00:00:00Z')), ticks(utcNow())), lessOrEquals(ticks(coalesce(item()?['Check_x0020_Out_x0020_To'], '1900-01-01T00:00:00Z')), ticks(addHours(utcNow(), 168))))"
          }
        },
        "Apply_to_each": {
          "runAfter": { "Filter_array": ["Succeeded"] },
          "type": "Foreach",
          "foreach": "@body('Filter_array')",
          "runtimeConfiguration": { "concurrency": { "repetitions": 1 } },
          "actions": {
            "cmp_CentralClassDate": {
              "runAfter": {},
              "type": "Compose",
              "inputs": "@convertTimeZone(item()?['Check_x0020_Out_x0020_To'], 'UTC', 'Central Standard Time', 'dddd, MMMM d, yyyy')"
            },
            "cmp_CentralClassTime": {
              "runAfter": { "cmp_CentralClassDate": ["Succeeded"] },
              "type": "Compose",
              "inputs": "@concat(convertTimeZone(item()?['Check_x0020_Out_x0020_To'], 'UTC', 'Central Standard Time', 'h:mm tt'), ' - ', convertTimeZone(item()?['Check_x0020_Out_x0020_From'], 'UTC', 'Central Standard Time', 'h:mm tt'))"
            },
            "cmp_ManagerCC": {
              "runAfter": { "cmp_CentralClassTime": ["Succeeded"] },
              "type": "Compose",
              "inputs": "@if(and(not(equals(coalesce(item()?['studentManagerEmail_text'], ''), '')), endsWith(toLower(coalesce(item()?['studentManagerEmail_text'], '')), '@va.gov')), item()?['studentManagerEmail_text'], '')"
            },
            "cmp_ToRecipient": {
              "runAfter": { "cmp_ManagerCC": ["Succeeded"] },
              "type": "Compose",
              "inputs": "@if(variables('varTestMode'), variables('varTestRecipient'), item()?['studentEmail_text'])"
            },
            "cmp_CcRecipient": {
              "runAfter": { "cmp_ToRecipient": ["Succeeded"] },
              "type": "Compose",
              "inputs": "@if(variables('varTestMode'), '', outputs('cmp_ManagerCC'))"
            },
            "cmp_Style": {
              "runAfter": { "cmp_CcRecipient": ["Succeeded"] },
              "type": "Compose",
              "inputs": "<meta http-equiv=\"Content-Type\" content=\"text/html; charset=utf-8\">\n<table style=\"max-width:1200px;width:100%;margin:0 auto;font-family:Arial,sans-serif;border-collapse:collapse;background-color:#D5FFFF;\" border=\"1\" cellspacing=\"0\" cellpadding=\"0\">\n  <tr>\n    <td style=\"background-color:#0066cc;padding:15px;text-align:center;\">\n      <span style=\"color:#ffffff;font-size:9px;font-weight:bold;letter-spacing:1px;display:inline-block;\"> - AN AUTOMATED REMINDER FROM THE EDWARD HINES JR. VA HOSPITAL - </span>\n      <h2 style=\"background-color:#0066cc;color:#ffffff;padding:8px 14px;border-radius:25px;font-size:20px;font-weight:bold;display:inline-block;margin:12px 0 5px 0;\">&#9200;&nbsp;&nbsp;REMINDER: Your EHRM Learning Lab is in 1 Week</h2>\n      <div style=\"color:#ffffff;font-size:12px;\">\n        <a style=\"color:#cfe8ff;text-decoration:underline;\" href=\"https://www.va.gov/hines-health-care/\" target=\"_blank\">Edward Hines Jr. VA Hospital</a>\n        &nbsp;|&nbsp;\n        <a style=\"color:#cfe8ff;text-decoration:underline;\" href=\"https://www.va.gov/\" target=\"_blank\">U.S. Department of Veterans Affairs</a>\n      </div>\n    </td>\n  </tr>"
            },
            "cmp_Greeting": {
              "runAfter": { "cmp_CcRecipient": ["Succeeded"] },
              "type": "Compose",
              "inputs": "<tr><td style=\"padding:20px 15px 0 15px;\">\n    <table style=\"width:100%;background-color:#d4edda;border-left:5px solid #28a745;border-collapse:collapse;\" border=\"0\" cellspacing=\"0\" cellpadding=\"0\">\n      <tr><td style=\"padding:15px;\">\n        <h3 style=\"color:#155724;margin:0 0 10px 0;font-size:20px;font-weight:bold;\">&#128075;&nbsp;&nbsp;Hello @{item()?['studentName_text']}!</h3>\n        <p style=\"color:#155724;margin:0;font-size:15px;line-height:1.6;\">This is a friendly reminder that your <strong>578 EHRM Learning Lab</strong> training session is scheduled to begin <strong>one week from today</strong>. Please review the details below and make sure your Sandbox access is ready.</p>\n      </td></tr>\n    </table>\n  </td></tr>"
            },
            "cmp_EventDetails": {
              "runAfter": { "cmp_CcRecipient": ["Succeeded"] },
              "type": "Compose",
              "inputs": "<tr><td style=\"padding:20px 15px 0 15px;\">\n    <table style=\"width:100%;border:4px solid #0066cc;border-collapse:collapse;background-color:#e7f3ff;\" border=\"0\" cellspacing=\"0\" cellpadding=\"0\">\n      <tr><td style=\"background-color:#0066cc;color:#ffffff;padding:10px 12px;font-size:16px;font-weight:bold;\">&#128197;&nbsp;&nbsp;Event Details</td></tr>\n      <tr><td style=\"padding:10px;background-color:#ffffff;\">\n        <table style=\"width:100%;\" border=\"0\" cellspacing=\"0\" cellpadding=\"6\">\n          <tr><td style=\"color:#0066cc;font-size:12px;width:28%;vertical-align:top;\">Training Scenario:</td>\n              <td style=\"font-size:16px;color:#333333;\"><strong>578 EHRM Learning Lab &#8211; @{item()?['reservationScenario_text']}</strong></td></tr>\n          <tr><td style=\"color:#0066cc;font-size:12px;vertical-align:top;\">Training Role:</td>\n              <td style=\"font-size:16px;color:#333333;\"><strong>@{item()?['reservationRole_text']}</strong></td></tr>\n          <tr><td style=\"color:#0066cc;font-size:12px;vertical-align:top;\">Class Date:</td>\n              <td style=\"font-size:16px;color:#333333;\"><strong>@{outputs('cmp_CentralClassDate')}</strong></td></tr>\n          <tr><td style=\"color:#0066cc;font-size:12px;vertical-align:top;\">Class Time:</td>\n              <td style=\"font-size:16px;color:#333333;\"><strong>@{outputs('cmp_CentralClassTime')} (Central)</strong></td></tr>\n          <tr><td style=\"color:#0066cc;font-size:12px;vertical-align:top;\">Class Location:</td>\n              <td style=\"font-size:16px;color:#333333;\"><strong>@{item()?['reservationRoom_text']}, @{item()?['reservationFloor_text']}, @{item()?['reservationBuilding_text']}, @{item()?['reservationDivision_text']}</strong></td></tr>\n        </table>\n      </td></tr>\n    </table>\n  </td></tr>"
            },
            "cmp_Prereqs": {
              "runAfter": { "cmp_CcRecipient": ["Succeeded"] },
              "type": "Compose",
              "inputs": "<tr><td style=\"padding:20px 15px 0 15px;\">\n    <table style=\"width:100%;border:4px solid #155724;border-collapse:collapse;\" border=\"0\" cellspacing=\"0\" cellpadding=\"0\">\n      <tr><td style=\"background-color:#155724;color:#ffffff;padding:10px 12px;font-size:18px;font-weight:bold;\">&#128680;&nbsp;&nbsp;Final Prerequisite Check</td></tr>\n      <tr><td style=\"padding:10px;background-color:#ffffff;\">\n        <p style=\"color:#0D0D0D;margin:0 0 8px 0;font-size:15px;line-height:1.6;\">With one week to go, you <b><u>must</u></b> already have working Sandbox access. If you do not, act <b>today</b>:</p>\n        <ol style=\"margin:0;padding-left:18px;font-size:14px;color:#0D0D0D;line-height:1.5;\">\n          <li>Confirm you completed the TMS <strong>\"EHRM Sandbox Login and Orientation Video\"</strong> course (NFED #4686318).</li>\n          <li>Confirm you received the provisioning email from <strong>VA-Account-Provisioning_US@oracle.com</strong>.</li>\n          <li><strong>Log in</strong> to your assigned Sandbox web portal to verify access now &mdash; do not wait for class day.</li>\n          <li>If you still cannot log in, contact the <a style=\"color:#000080;text-decoration:underline;\" href=\"mailto:VAEHRMSandbox@va.gov\">VA EHRM Sandbox</a> national team <b>immediately</b>.</li>\n        </ol>\n      </td></tr>\n    </table>\n  </td></tr>"
            },
            "cmp_Footer": {
              "runAfter": { "cmp_CcRecipient": ["Succeeded"] },
              "type": "Compose",
              "inputs": "<tr><td style=\"padding:20px 15px 0 15px;\">\n    <table style=\"width:100%;border:4px solid #6c757d;border-collapse:collapse;background-color:#fff9e6;\" border=\"0\" cellspacing=\"0\" cellpadding=\"0\">\n      <tr><td style=\"background-color:#6c757d;color:#ffffff;padding:10px 12px;font-size:16px;font-weight:bold;\">&#10067;&nbsp;&nbsp;Questions or Need Assistance?</td></tr>\n      <tr><td style=\"padding:15px;background-color:#ffffff;\">\n        <p style=\"margin:0 0 10px 0;font-size:14px;color:#333333;\">Contact the Edward Hines Jr. VA Hospital's EHRM Team:</p>\n        <p style=\"margin:0 0 6px 0;font-size:14px;color:#333333;\">&#128222;&nbsp;&nbsp;Clinical Informatics help line: <a style=\"color:#000080;text-decoration:underline;\" href=\"tel:+17082022777\">(708) 202-2777</a></p>\n        <p style=\"margin:0;font-size:14px;color:#333333;\">&#128231;&nbsp;&nbsp;<a style=\"color:#000080;text-decoration:underline;\" href=\"mailto:VHAHINInformaticsTrainingAndSupport@va.gov\">VHAHINInformaticsTrainingAndSupport@va.gov</a></p>\n        <p style=\"margin:12px 0 0 0;font-size:13px;color:#333333;\">Keep your Registration ID (<strong><u>@{item()?['ID']}</u></strong>) handy when contacting us.</p>\n      </td></tr>\n    </table>\n  </td></tr>\n  <tr><td style=\"padding:8px;background-color:#1f4e79;border-top:4px solid #e03e2d;text-align:center;\">\n    <p style=\"margin:0;color:#ffffff;font-size:12px;\"><i>Automated reminder from the Clinical Informatics Team at Edward Hines Jr. VA Hospital. <strong>Please do not reply to this email.</strong></i></p>\n  </td></tr>\n</table>"
            },
            "cmp_FullBody": {
              "runAfter": {
                "cmp_Style": ["Succeeded"],
                "cmp_Greeting": ["Succeeded"],
                "cmp_EventDetails": ["Succeeded"],
                "cmp_Prereqs": ["Succeeded"],
                "cmp_Footer": ["Succeeded"]
              },
              "type": "Compose",
              "inputs": "@concat(outputs('cmp_Style'), outputs('cmp_Greeting'), outputs('cmp_EventDetails'), outputs('cmp_Prereqs'), outputs('cmp_Footer'))"
            },
            "Send_an_email_(V2)": {
              "runAfter": { "cmp_FullBody": ["Succeeded"] },
              "type": "OpenApiConnection",
              "inputs": {
                "parameters": {
                  "emailMessage/To": "@outputs('cmp_ToRecipient')",
                  "emailMessage/Subject": "@concat('Reminder (1 Week): EHRM Learning Lab - ', item()?['reservationScenario_text'], ' on ', outputs('cmp_CentralClassDate'))",
                  "emailMessage/Body": "@outputs('cmp_FullBody')",
                  "emailMessage/From": "HINClinicalAnalytics@va.gov;",
                  "emailMessage/Cc": "@outputs('cmp_CcRecipient')",
                  "emailMessage/ReplyTo": "VHAHINInformaticsTrainingAndSupport@va.gov",
                  "emailMessage/Importance": "Normal"
                },
                "host": {
                  "apiId": "/providers/Microsoft.PowerApps/apis/shared_office365",
                  "connectionName": "shared_office365",
                  "operationId": "SendEmailV2"
                },
                "authentication": "@parameters('$authentication')"
              }
            },
            "Post_card_in_a_chat_or_channel": {
              "runAfter": { "Send_an_email_(V2)": ["Succeeded"] },
              "type": "OpenApiConnection",
              "inputs": {
                "parameters": {
                  "poster": "Flow bot",
                  "location": "Chat with Flow bot",
                  "body/recipient": "@outputs('cmp_ToRecipient')",
                  "body/messageBody": "{\n  \"$schema\": \"https://adaptivecards.io/schemas/adaptive-card.json\",\n  \"type\": \"AdaptiveCard\",\n  \"version\": \"1.4\",\n  \"body\": [\n    { \"type\": \"Container\", \"style\": \"accent\", \"bleed\": true, \"items\": [ { \"type\": \"TextBlock\", \"text\": \"\u23F0 REMINDER: Your EHRM Learning Lab is in 1 Week\", \"weight\": \"Bolder\", \"size\": \"Large\", \"wrap\": true } ] },\n    { \"type\": \"TextBlock\", \"text\": \"Hello @{item()?['studentName_text']}! Your 578 EHRM Learning Lab session begins one week from today. Please confirm your Sandbox access is ready.\", \"wrap\": true },\n    { \"type\": \"FactSet\", \"facts\": [\n      { \"title\": \"Scenario:\", \"value\": \"@{item()?['reservationScenario_text']}\" },\n      { \"title\": \"Role:\", \"value\": \"@{item()?['reservationRole_text']}\" },\n      { \"title\": \"Date:\", \"value\": \"@{outputs('cmp_CentralClassDate')}\" },\n      { \"title\": \"Time:\", \"value\": \"@{outputs('cmp_CentralClassTime')} (Central)\" },\n      { \"title\": \"Location:\", \"value\": \"@{item()?['reservationRoom_text']}, @{item()?['reservationFloor_text']}, @{item()?['reservationBuilding_text']}, @{item()?['reservationDivision_text']}\" },\n      { \"title\": \"Registration ID:\", \"value\": \"@{item()?['ID']}\" }\n    ] },\n    { \"type\": \"Container\", \"style\": \"warning\", \"showBorder\": true, \"items\": [\n      { \"type\": \"TextBlock\", \"text\": \"Final prerequisite check - act today if not already done:\", \"weight\": \"Bolder\", \"wrap\": true, \"color\": \"Warning\" },\n      { \"type\": \"TextBlock\", \"text\": \"1) Complete the TMS Sandbox course (NFED #4686318).  2) Confirm the Oracle provisioning email (VA-Account-Provisioning_US@oracle.com).  3) Log in to your Sandbox portal now to verify access.  4) Trouble? Contact VAEHRMSandbox@va.gov immediately.\", \"wrap\": true } ] },\n    { \"type\": \"TextBlock\", \"text\": \"Questions? Clinical Informatics: (708) 202-2777 - VHAHINInformaticsTrainingAndSupport@va.gov\", \"wrap\": true, \"size\": \"Small\", \"isSubtle\": true }\n  ],\n  \"actions\": [\n    { \"type\": \"Action.OpenUrl\", \"title\": \"Open the 578 EHRM Training App\", \"style\": \"positive\", \"url\": \"https://apps.gov.powerapps.us/play/e/default-e95f1b23-abaf-45ee-821d-b7ab251ab3bf/a/d0958d55-fe85-425c-83f6-03c659bf4079\" }\n  ]\n}",
                  "body/isAlert": true
                },
                "host": {
                  "apiId": "/providers/Microsoft.PowerApps/apis/shared_teams",
                  "connectionName": "shared_teams",
                  "operationId": "PostCardToConversation"
                },
                "authentication": "@parameters('$authentication')"
              }
            },
            "Update_item": {
              "runAfter": { "Send_an_email_(V2)": ["Succeeded"] },
              "type": "OpenApiConnection",
              "inputs": {
                "parameters": {
                  "dataset": "https://dvagov.sharepoint.com/sites/HinesInformatics&AdvancedAnalytics/578_EHRM_TrainingApp",
                  "table": "b7c9bc66-7839-49a4-a55d-5e45dd6870d2",
                  "id": "@item()?['ID']",
                  "item/Title": "@item()?['Title']",
                  "item/reminderStudent1wPreClass_text": "Reminder ChatBot Sent:   @{formatDateTime(utcNow(), 'MM/dd/yyyy')} @ @{formatDateTime(utcNow(), 'HH:mm:ss')}"
                },
                "host": {
                  "apiId": "/providers/Microsoft.PowerApps/apis/shared_sharepointonline",
                  "connectionName": "shared_sharepointonline",
                  "operationId": "PatchItem"
                },
                "authentication": "@parameters('$authentication')"
              }
            }
          }
        }
      },
      "outputs": {}
    },
    "connectionReferences": {
      "shared_sharepointonline": {
        "connectionName": "f3f51e7fd76043898aa98c3410ec147d",
        "source": "Embedded",
        "id": "/providers/Microsoft.PowerApps/apis/shared_sharepointonline",
        "tier": "NotSpecified",
        "apiName": "sharepointonline",
        "isProcessSimpleApiReferenceConversionAlreadyDone": false
      },
      "shared_teams": {
        "connectionName": "5ce14064d54c466a9f4339a354ebbaa3",
        "source": "Embedded",
        "id": "/providers/Microsoft.PowerApps/apis/shared_teams",
        "tier": "NotSpecified",
        "apiName": "teams",
        "isProcessSimpleApiReferenceConversionAlreadyDone": false
      },
      "shared_office365": {
        "connectionName": "b5ded37f60204c5e9bdc2373272335c6",
        "source": "Embedded",
        "id": "/providers/Microsoft.PowerApps/apis/shared_office365",
        "tier": "NotSpecified",
        "apiName": "office365",
        "isProcessSimpleApiReferenceConversionAlreadyDone": false
      }
    },
    "flowFailureAlertSubscribed": false,
    "isManaged": false
  }
}
```

---

## 2. manifest.json
*(keep the asset folder in your zip named to match this GUID, exactly as your original export did)*

```json
{"packageSchemaVersion":"1.0","flowAssets":{"assetPaths":["ecd1d899-5df4-4795-a98b-f1a1b55ee837"]}}
```

---

## 3. apisMap.json
*(unchanged from your export — same three connectors)*

```json
{"shared_sharepointonline":"b7a19980-d1d5-4e59-958e-7a830009aab3","shared_teams":"265925bf-b22c-4735-941e-ccd305926167","shared_office365":"f2da7bcf-890c-4539-ac3e-2e1d977ffa87"}
```

---

## 4. connectionsMap.json
*(unchanged from your export — maps straight back to your existing connections)*

```json
{"shared_sharepointonline":"0f6b0251-8561-4244-9908-896231504893","shared_teams":"4fa05f00-8186-4c6f-8122-4541fff128df","shared_office365":"120f76dd-d49e-4703-969f-8bee43bf1de8"}
```

---

## Post-import checklist
1. Open the flow; confirm all three connections resolved (SharePoint / Teams / Office 365). Re-pick any that show a warning.
2. **Verify internal column names** in the designer, especially `Check_x0020_Out_x0020_To` and `Check_x0020_Out_x0020_From`. If your list's internal names differ, fix them in the Filter array + the two `cmp_CentralClassTime/Date` composes.
3. Confirm `varTestMode = true`, then **Test → Manually → Run flow**. Everything should land at Kyle.Coder@va.gov with no CC.
4. Check the Central times (and that a post-Nov-1 class shows CST) and that the stamp writes to `reminderStudent1wPreClass_text` on the test rows.
5. Flip `varTestMode = false`, Save, leave **On** for daily 7:00 a.m. Central runs. Turn **Off** after Dec 9.
```

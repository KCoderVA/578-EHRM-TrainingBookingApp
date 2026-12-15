---
name: canvasCoauthoring
description: Sets up and runs a live Power Apps canvas app coauthoring session (Canvas Authoring MCP) on a VA / GCC (make.gov.powerapps.us) enterprise machine — machine prerequisites, MCP connection, sync/edit/compile/verify loop, crash recovery, and hand-off to Save/Publish/export. Use when asked to edit a canvas app live, connect to Power Apps Studio, or fix/rebuild canvas screens through coauthoring.
---

<!--
   Copyright 2026-12-11 Coder, Kyle J. (github.com/KCoderVA)

   Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License. You may obtain a copy of the License at

       http://www.apache.org/licenses/LICENSE-2.0

   Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the License for the specific language governing permissions and limitations under the License.
-->

# Canvas app live coauthoring — setup and operating guide (agent instructions)

You are working with the user inside a **live Power Apps Studio coauthoring session**. You edit the
app's `.pa.yaml` source locally and push it into the user's open Studio tab through the
**Canvas Authoring MCP server** (`canvas-authoring`). This guide is the exact, proven order of
operations from a long production session on the VA enterprise network (GCC / `make.gov.powerapps.us`,
Windows 11, network-share workspaces). Follow it step by step; every rule below exists because the
alternative failed at least once.

---

## 0. Values to collect (ask the user only for what you cannot read yourself)

| Value | Where it comes from | VA example (this user) |
|---|---|---|
| Studio URL | The browser address bar while the app is open **in edit mode** | `https://make.gov.powerapps.us/e/Default-e95f1b23-abaf-45ee-821d-b7ab251ab3bf/canvas/?action=edit&app-id=...` |
| `environment_id` | Path segment after `/e/` | `Default-e95f1b23-abaf-45ee-821d-b7ab251ab3bf` |
| `app_id` | URL-decode `app-id`, take the GUID after the last `/` | `d0958d55-fe85-425c-83f6-03c659bf4079` (578 EHRM Training App) |
| `environment_category` | From the host name: `make.gov.powerapps.us` → **`gov`**; `make.powerapps.com` → `prod`; `make.high.powerapps.us` → `high`; `make.apps.appsplatform.us` → `dod` | `gov` |
| `login_hint` | The user's work UPN (prevents picking a cached wrong account) | `Kyle.Coder@va.gov` |
| Tenant | Only needed for B2B guest access (`tenant_id`) | VA tenant `e95f1b23-abaf-45ee-821d-b7ab251ab3bf` (normally omit) |

---

## 1. One-time machine setup (brand-new Windows computer)

Run in **PowerShell 7** (not Windows PowerShell 5.1). Use `winget` with `--scope user` where elevation
is not available on locked-down VA machines.

```powershell
# Core tools
winget install --id Microsoft.PowerShell        -e --source winget
winget install --id Git.Git                     -e --source winget
winget install --id Microsoft.VisualStudioCode  -e --source winget --scope user
winget install --id GitHub.cli                  -e --source winget

# REQUIRED: .NET 10 SDK — the Canvas Authoring MCP server is launched with `dnx` (ships with .NET 10)
winget install --id Microsoft.DotNet.SDK.10     -e --source winget

# Recommended helpers (YAML editing/inspection scripts, Power Platform CLI)
winget install --id astral-sh.uv                -e --source winget   # fast Python installer/venv tool
uv python install 3.13
dotnet tool install --global Microsoft.PowerApps.CLI.Tool            # `pac` (export/unpack/pack)
winget install --id OpenJS.NodeJS               -e --source winget   # optional (some plugins/tools)
```

Open a **new** terminal and verify — every line must resolve:

```powershell
pwsh --version; git --version; gh --version
dotnet --list-sdks        # must list 10.x.y or newer
Get-Command dnx           # C:\Program Files\dotnet\dnx.cmd
pac help | Select-Object -First 3
```

**Python venv for YAML helper scripts — LOCAL DISK ONLY.** Never create a venv on a network drive
(`S:\`, `\\v12.med.va.gov\...`) or a OneDrive-synced folder; native modules hang over SMB.

```powershell
uv venv "$env:USERPROFILE\.venvs\canvas-tools" --python 3.13
& "$env:USERPROFILE\.venvs\canvas-tools\Scripts\python.exe" -m pip install pyyaml pillow
```

**NuGet reachability.** `dnx` downloads the `Microsoft.PowerApps.CanvasAuthoring.McpServer` package from
nuget.org the first time it starts. If the MCP server never comes up, check `dotnet nuget list source`
shows nuget.org enabled and that the VA proxy allows `api.nuget.org`.

---

## 2. Install the agent plugin (registers the MCP server and the canvas skills)

GitHub Copilot CLI / Copilot SDK hosts (VS Code also picks these up):

```powershell
copilot plugin marketplace add microsoft/power-platform-skills
copilot plugin install canvas-apps@power-platform-skills
```

In-chat equivalents: `/plugin marketplace add microsoft/power-platform-skills` then
`/plugin install canvas-apps@power-platform-skills`. In VS Code you can also search Extensions/Chat for
`@agentPlugins canvas apps` and install **Canvas Apps** (Microsoft).

The plugin's `.mcp.json` registers the server as:

```json
{ "mcpServers": { "canvas-authoring": { "command": "dnx", "args": ["Microsoft.PowerApps.CanvasAuthoring.McpServer", "--yes"] } } }
```

**Manual fallback** if the plugin is not available: add the same server to VS Code user
`%APPDATA%\Code\User\mcp.json` (VS Code format) …

```json
{ "servers": { "canvas-authoring": { "type": "stdio", "command": "dnx", "args": ["Microsoft.PowerApps.CanvasAuthoring.McpServer", "--yes"] } } }
```

… or to Copilot CLI `%USERPROFILE%\.copilot\mcp-config.json` (`mcpServers` format, as above). Restart the
host afterwards. If the tools still do not appear, run `dotnet --list-sdks` — a missing .NET 10 SDK is the
usual cause.

The plugin also ships the `canvas-app`, `configure-canvas-mcp`, and `add-data-source` skills plus
reference guides (`references/*.md`: YamlSyntax, ControlGuide, LayoutGuide, PowerFxGuide, QAChecks, …).
Read the `canvas-app` skill before editing.

---

## 3. Prepare Power Apps Studio (the user does this)

1. Open the app at the maker portal (**`make.gov.powerapps.us`** for VA) in **Edit** mode.
2. **Settings → Updates → Coauthoring → On.** Save the app once if Studio asks.
3. **Keep this browser tab open for the whole session.** Closing or reloading it ends the coauthoring
   session; pushes then go nowhere until you reconnect.
4. Give the agent the full Studio URL (section 0).

---

## 4. Connect (agent) — exact order

1. **Load the deferred tools first.** The canvas tools are usually deferred: run the tool search for
   "canvas authoring connect sync compile describe_control" and use the returned `canvas-authoring-*` tools.
2. Call **`connect`**:
   ```text
   connect(environment_id: "Default-<tenant-guid>", app_id: "<app-guid>",
           environment_category: "gov", login_hint: "<user UPN>")
   ```
   Sign-in uses the Windows broker / browser; the user may have to approve a prompt. On 401/403 retry with
   `force_account_select: true`; on headless hosts use `auth_flow: "devicecode"`.
3. Call **`list_data_sources`** once. On this network the first `sync_canvas` returned **zero files** until
   a reconnect plus `list_data_sources` warmed the session.
4. Call **`sync_canvas`** into a **brand-new, empty directory on local disk** — e.g. the agent session
   folder `...\files\s01_live\`. Never sync into the repository, a UNC/`S:\` path, a OneDrive folder, a
   folder containing non-`.pa.yaml` files, or a folder you have already synced into.
5. Sanity check: the directory contains `App.pa.yaml`, `_EditorState.pa.yaml`, one `<Screen>.pa.yaml` per
   screen, and `Components\`. If it is empty: reconnect → `list_data_sources` → sync into another new dir.
6. Optional test push (proves the round trip): add one harmless label to a screen, compile, ask the user to
   confirm it appeared in Studio, then remove it with a second push.

---

## 5. The edit → push → verify loop (repeat for every change)

Number the folders so history is reconstructable: `sNN_live` = pristine sync, `pNN` = what you pushed.

1. **`connect` again right before every compile.** A stale connection silently validates a cached copy and
   pushes nothing.
2. **`sync_canvas` into a new `sNN_live`** and diff it against the previous one — the user edits in Studio
   too, and you must build on their latest state, never copy an old file over it:
   ```powershell
   git --no-pager -c core.autocrlf=false diff --no-index --stat <prev>\ <sNN_live>\
   ```
3. Copy `sNN_live` → `pNN` and edit **only** `pNN`.
4. **Look up every control before writing it:** `describe_control` (and `list_controls` for the name).
   Copy the `Control:` value, `Variant`, property names, and the exact `Enum name:` verbatim. Never guess a
   property. Use `get_data_source_schema` for SharePoint/Dataverse column names.
5. Edit with scripts, not by hand, on large files (screens reach 100–400 KB): a local-venv Python script
   piped from a PowerShell here-string, with **assert-count** replacements so a wrong match fails loudly.
   Write **UTF-8 without BOM, LF** line endings.
6. Bump an app version variable on every push (e.g. `Set(varRepoVersion, "1.8.NN")` in `App.OnStart`) so
   the user can see in Studio which push they are looking at.
7. **`compile_canvas`** on `pNN`. It validates the whole app (server state merged with your files) and, when
   there are **0 errors**, pushes into the live Studio session. The header can still say
   "✗ Validation FAILED" when only warnings exist — that is a successful push. Output is large and is saved
   to a temp file: grep it for `error` and record the baseline warning count (e.g. 201).
8. **Verify**: `sync_canvas` into another new dir and diff it against `pNN` (no differences in the files you
   changed = the push landed). Tell the user what to look at in Studio.
9. Ask the user to **Save (Ctrl+S, focus inside the Studio frame) and Publish** after meaningful milestones.
   Coauthoring changes are not saved by themselves and **sessions expire overnight**.

---

## 6. Hard rules and gotchas (all learned the hard way)

**Pushing**
- A push only happens on a **clean whole-app compile**. Pre-existing errors anywhere in the app block every
  push — fix or stub them first (one session started at 143 errors).
- **Keep pushes small** (one screen / a few properties). Large pushes — big `HtmlText` blocks, many files,
  many images, or new parent containers wrapping existing controls — repeatedly **crashed Studio**. The
  server kept the pushed state each time, but re-parented controls rendered broken or reordered.
- **Prefer property-only edits and additions.** Do not delete or re-parent controls through coauthoring;
  add new controls with new names and hide the old ones, or ask the user to delete them in Studio.
- Deleting a local screen file alone does **not** delete the screen (the compile merges with server
  state); removing it from `_EditorState.pa.yaml` ScreensOrder as well does.
- Never re-sync into a directory that holds unpushed local edits — the sync overwrites them.
- Never `Navigate()` from `App.OnStart` or from the start screen's `OnVisible`.

**YAML / Power Fx**
- Control names are unique across the **whole app** — prefix per screen (`btnHtmlSubmit`, `lblHelpTitle`).
- HTML inside a Power Fx string: single-quoted attributes only, no `"` (or double it as `""`).
- A plain YAML scalar containing `": "` breaks parsing — use a `|-` block scalar, indented deeper than the
  key, with uniform indentation on every line. Duplicate property keys are YAML errors.
- A gallery cannot reference its own `TemplateSize`/`WrapCount`; inline the numbers. Inside a stretching
  AutoLayout parent, set gallery `Width` explicitly from `App.Width`.
- `HtmlViewer` has no `Overflow` property; it scrolls on its own.
- Enum members starting with a digit must be quoted (`DecimalPrecision.'1'`).
- Apps cannot load images from a private repo; host them on a public URL (e.g. GitHub Pages) and use
  `<img src='https://...'>`.

**Workspace / environment**
- On this machine the agent's file `edit`/`create` tools sometimes reject `S:\` / UNC paths — write repo
  files with Python or `[IO.File]::WriteAllText(path, text, [Text.UTF8Encoding]::new($false))`.
- PowerShell on `S:\` is slow; keep working copies of the app in the local session folder.
- Never edit `.unpacked` source in a repo; it is produced by `pac canvas unpack` from an export.
- Maintainer profiles wrap tools in functions; quote comma lists (`gh ... --json 'a,b'`).
- Respect the user's request about sub-agents — in this environment, delegated canvas builders were slower
  and less reliable than direct small edits.

---

## 7. Crash / reload recovery

1. Tell the user to stop clicking, reload the Studio tab (or open the edit URL in a new tab), and wait for
   the app to open fully.
2. `connect` → `list_data_sources` → `sync_canvas` into a new dir → diff against your last `pNN`.
3. Identical → the push survived; continue. Different → re-apply your change on top of the fresh sync
   (smaller this time) and push again.
4. If the app is broken, the user can restore an earlier saved version from **File → Version history**
   (or the app's *Details → Versions* in the maker portal).

---

## 8. After the session — get the changes into source control

1. The user **Saves and Publishes** in Studio.
2. Export: Studio **File → Save as → This computer** (or `pac canvas download`) → put the `.msapp` in the
   repo's `src/powerApps/.msapp/` with the version prefix.
3. Unpack (never hand-edit the result):
   ```powershell
   pac auth create --cloud UsGov --environment <environment-id>     # once; VA uses the UsGov cloud
   pac canvas unpack --msapp <app>.msapp --sources src\powerApps\.unpacked\layoutSourceCode --layout SourceCode
   pac canvas unpack --msapp <app>.msapp --sources src\powerApps\.unpacked\layoutDefault     # omit --layout for Default
   ```
   (`pac canvas unpack` has no `--layout Default`; flags are `--sources`/`--overwrite`.)
4. Until the export exists, keep reference copies of the synced screens (with a license header, personal
   e-mails redacted) and record every pushed version in the changelog.

---

## 9. Quick troubleshooting

| Symptom | Cause / fix |
|---|---|
| `canvas-authoring-*` tools missing | Run the tool search; then check plugin installed, `dotnet --list-sdks` ≥ 10, nuget.org reachable; restart the host |
| `connect` 401/403 or wrong account | Pass `login_hint`; retry with `force_account_select: true` |
| `sync_canvas` returns no files | Studio tab not open/edit mode or coauthoring off → reconnect, `list_data_sources`, sync to a new dir |
| Compile "passes" but nothing changes in Studio | Stale connection → `connect` immediately before `compile_canvas`; or errors > 0 elsewhere in the app |
| "Validation FAILED" with 0 errors | Warnings only — the push happened; verify by syncing |
| Studio goes blank/crashes after a push | Push too large; reload, re-sync, verify, continue with smaller pushes |
| Local edits vanished | You synced into the working dir — always sync into a new dir |
| `An entity with name '...' already exists` | Control name reused on another screen — rename with a per-screen prefix |
| `Name isn't recognized` on an enum | Copy the exact `Enum name:` from `describe_control` |

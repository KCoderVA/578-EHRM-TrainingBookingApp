<#
    Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)

    Licensed under the Apache License, Version 2.0 (the "License");
    you may not use this file except in compliance with the License.
    You may obtain a copy of the License at

        http://www.apache.org/licenses/LICENSE-2.0

    Unless required by applicable law or agreed to in writing, software
    distributed under the License is distributed on an "AS IS" BASIS,
    WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
    See the License for the specific language governing permissions and
    limitations under the License.
#>

#Requires -Version 7.0

<#
.SYNOPSIS
    Lists Power Platform canvas apps with every available column, filtered on any column.

.DESCRIPTION
    Running this script (for example from the "Filter Canvas Apps (PAC CLI)" desktop shortcut)
    defines and loads the Get-FilteredCanvasApps function, runs it, and prints the results in the
    same terminal. By default it lists the canvas apps created by "Coder, Kyle J.".

    "pac canvas list" only prints Name, Created by and Modified on, but the Power Platform API it
    calls returns ~140 fields per app (app ID, environment, owner, publish history, sharing,
    connectors, Dataverse tables, DLP status, play links, ...). Get-FilteredCanvasApps reads the
    environment from the active PAC CLI auth profile, gets a token with "pac auth token" (no
    sign-in prompt), calls that same API, and flattens every field into its own column. If the
    API call fails it falls back to the three columns parsed from "pac canvas list".

    The leading columns are Name, CreatedBy, ModifiedOn, CommitMessage (the version note saved with
    the app's latest version), MyRole and MyPermissions (your access, including access through
    groups or tenant-wide sharing). -ElevatedOnly keeps only apps where your access is above
    view-only: Owner, CanEdit (shown as Co-owner in the maker portal) or any other non-CanView role.

    Signed (SAS) storage URLs are shown without their signature query string.

    In this repository the script answers "which App ID is the 578 EHRM Training App?" - for
    example: Get-FilteredCanvasApps -SearchString '578 EHRM Training App' -SearchColumn Name
    returns the AppId that "pac canvas download --name <AppId>" needs.

    Desktop shortcut targets:
        "C:\Program Files\PowerShell\7\pwsh.exe" -NoExit -NoProfile -ExecutionPolicy Bypass -File "<repo>\src\scripts\pwsh\powerPlatform\CLI-FilterCanvasApps.ps1"
        "C:\Program Files\PowerShell\7\pwsh.exe" -NoExit -NoProfile -ExecutionPolicy Bypass -File "<repo>\src\scripts\pwsh\powerPlatform\CLI-FilterCanvasApps.ps1" -ElevatedOnly

    Dot-source the script to load the function without running it:
        . .\src\scripts\pwsh\powerPlatform\CLI-FilterCanvasApps.ps1

.PARAMETER SearchString
    Text to match as *SearchString* (wildcards allowed). Defaults to "Coder, Kyle J.", or to every
    app when -ElevatedOnly is used. Pass an empty string to list every app.

.PARAMETER SearchColumn
    Column to search. Defaults to "CreatedBy". Any output column works, e.g. Name, ModifiedOn,
    CommitMessage, MyRole, AppId, OwnerEmail, Status, Connectors, DataverseTables.

.PARAMETER Environment
    Environment ID or URL. Defaults to the active PAC CLI auth profile's environment.

.PARAMETER ElevatedOnly
    Returns only apps where your access is above view-only (Owner, CanEdit/Co-owner, ...). Searches
    every app, not just the ones you created, unless -SearchString is also passed.

.EXAMPLE
    .\CLI-FilterCanvasApps.ps1
    Lists every canvas app created by "Coder, Kyle J." with all columns.

.EXAMPLE
    .\CLI-FilterCanvasApps.ps1 -ElevatedOnly
    Lists every canvas app you own, co-own or can edit, whoever created it.

.EXAMPLE
    Get-FilteredCanvasApps -ElevatedOnly -SearchString "578" -SearchColumn Name
    Lists apps with "578" in the name that you own, co-own or can edit.

.EXAMPLE
    Get-FilteredCanvasApps -SearchString "578_TemplateApp" -SearchColumn Name

.EXAMPLE
    Get-FilteredCanvasApps -SearchString "12/7/2023" -SearchColumn ModifiedOn

.EXAMPLE
    Get-FilteredCanvasApps | Out-GridView
    Opens every column in a sortable grid window.

.NOTES
    Location : src/scripts/pwsh/powerPlatform/CLI-FilterCanvasApps.ps1
    Origin   : imported unchanged (v1.3.8) from the maintainer's sibling "Employee Recognition
               App" workspace (scripts\power-platform\CLI-FilterCanvasApps.ps1); only this help text
               and the license header were updated for this repository.
    Requires : PowerShell 7 and an authenticated Power Platform CLI profile (pac auth create).
    Notes    : -NoProfile in the shortcut is fine when pac is on PATH; if pac is only available as
               a profile shim, drop -NoProfile from the shortcut.
#>
[CmdletBinding()]
param (
    [string]$SearchString = 'Coder, Kyle J.',
    [string]$SearchColumn = 'CreatedBy',
    [string]$Environment,
    [switch]$ElevatedOnly
)

# Global scope keeps the function available in the shortcut's -NoExit window after the script finishes.
function global:Get-FilteredCanvasApps {
    <#
    .SYNOPSIS
        Returns Power Platform canvas apps with every available column, filtered on any column.
    .DESCRIPTION
        See Get-Help for CLI-FilterCanvasApps.ps1 for details.
    .EXAMPLE
        Get-FilteredCanvasApps -SearchString "Coder, Kyle J." -SearchColumn CreatedBy
    .EXAMPLE
        Get-FilteredCanvasApps -ElevatedOnly
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [string]$SearchString = 'Coder, Kyle J.',

        [ArgumentCompleter({
                param($commandName, $parameterName, $wordToComplete)
                'Name', 'CreatedBy', 'ModifiedOn', 'CommitMessage', 'MyRole', 'MyPermissions', 'AppId',
                'Description', 'Status', 'OwnerDisplayName', 'OwnerEmail', 'LastModifiedByDisplayName',
                'LastPublishedByDisplayName', 'Connectors', 'DataverseTables', 'AlmMode', 'AppPlanClassification',
                'EnvironmentName' |
                    Where-Object { $_ -like "$wordToComplete*" }
            })]
        [string]$SearchColumn = 'CreatedBy',

        [string]$Environment,

        [switch]$ElevatedOnly
    )

    function Invoke-Pac {
        param ([string[]]$Arguments)
        $output = @(& pac @Arguments 2>&1 | ForEach-Object { "$_" })
        $errors = @($output | Where-Object { $_ -match '^\s*Error:' })
        if ($LASTEXITCODE -ne 0 -or $errors) {
            $detail = if ($errors) { $errors -join ' ' } else { "exit code $LASTEXITCODE" }
            throw "'pac $($Arguments -join ' ')' failed: $detail"
        }
        $output
    }

    function Get-PacEnvironment {
        param ([string]$Environment)
        if (-not $Environment) {
            # pac keeps the active profile's environment in this file; "pac env who" re-queries Dataverse and takes ~30 s.
            try {
                $profileFile = Join-Path $env:LOCALAPPDATA 'Microsoft\PowerAppsCLI\authprofiles_v2.json'
                $current = (Get-Content -LiteralPath $profileFile -Raw | ConvertFrom-Json).Current
                $active = if ($current.UNIVERSAL) { $current.UNIVERSAL } else { @($current.PSObject.Properties.Value)[0] }
                if ($active.EnvironmentId) {
                    $id = $active.EnvironmentId
                    if ($active.EnvironmentType -eq 'Default' -and $id -notlike 'Default-*') { $id = "Default-$id" }
                    return [pscustomobject]@{ Id = $id; Name = $active.FriendlyName; Url = $active.Resource }
                }
            }
            catch { Write-Verbose "Could not read the active pac auth profile, using pac env who: $($_.Exception.Message)" }
        }

        $pacArgs = @('env', 'who')
        if ($Environment) { $pacArgs += '--environment', $Environment }
        $fields = @{}
        foreach ($line in Invoke-Pac $pacArgs) {
            if ($line -match '^\s+([^:]+):\s+(.+?)\s*$') { $fields[$Matches[1].Trim()] = $Matches[2] }
        }
        if (-not $fields['Environment ID']) { throw "'pac env who' did not return an Environment ID." }
        [pscustomobject]@{ Id = $fields['Environment ID']; Name = $fields['Friendly Name']; Url = $fields['Org URL'] }
    }

    function Get-PacApiAccess {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingConvertToSecureStringWithPlainText', '', Justification = 'pac auth token returns plain text; Invoke-RestMethod -Token requires a SecureString.')]
        param ()
        $lines = Invoke-Pac @('auth', 'token')
        $token = ($lines | Where-Object { $_ -match '^Token:\s*\S' } | Select-Object -Last 1) -replace '^Token:\s*'
        $resource = ($lines | Where-Object { $_ -match '^Resource:\s*\S' } | Select-Object -Last 1) -replace '^Resource:\s*'
        if (-not $token -or -not $resource) { throw "'pac auth token' did not return a Power Platform API token." }
        $token = $token.Trim()

        # The token's object ID lets the API include the caller's permissions on each app.
        $userObjectId = $null
        try {
            $payload = $token.Split('.')[1].Replace('-', '+').Replace('_', '/')
            $payload = $payload.PadRight($payload.Length + (4 - $payload.Length % 4) % 4, '=')
            $userObjectId = ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payload)) | ConvertFrom-Json).oid
        }
        catch { Write-Verbose "Could not read the user object ID from the token: $($_.Exception.Message)" }

        [pscustomobject]@{
            Token        = ConvertTo-SecureString -String $token -AsPlainText -Force
            ApiHost      = ([uri]$resource.Trim()).Host
            UserObjectId = $userObjectId
        }
    }

    function ConvertTo-PascalCase {
        param ([string]$Text)
        $Text.Substring(0, 1).ToUpperInvariant() + $Text.Substring(1)
    }

    function Hide-SasSignature {
        param ([string]$Text)
        # Signed storage URLs grant temporary download access; keep the address, drop the signature.
        [regex]::Replace($Text, '(https://[^\s"?]*\.blob\.core\.[^\s"?]*)\?[^\s"]*', '$1')
    }

    function ConvertTo-CellValue {
        param ($Value)
        if ($Value -is [datetime]) { return $Value.ToLocalTime() }
        if ($Value -is [string]) { return Hide-SasSignature $Value }
        $Value
    }

    function Join-Unique {
        param ([object[]]$Values)
        $set = [System.Collections.Generic.SortedSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($value in $Values) { if (-not [string]::IsNullOrWhiteSpace("$value")) { [void]$set.Add("$value") } }
        if ($set.Count) { $set -join '; ' }
    }

    $dynamicKeyPattern = '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$|[./:\s]'
    $columnAliases = @{ ExecutionRestrictionsDataLossPreventionEvaluationResult = 'DlpEvaluation' }

    function Add-FlatColumn {
        param ([System.Collections.Specialized.OrderedDictionary]$Row, [string]$Name, $Value)
        if ($columnAliases.ContainsKey($Name)) { $Name = $columnAliases[$Name] }

        if ($Value -is [System.Management.Automation.PSCustomObject]) {
            $properties = @($Value.PSObject.Properties)
            $keys = @($properties.Name)
            if ($keys.Count -eq 0) { $Value = $null }
            elseif (-not ('major', 'minor', 'build', 'revision').Where({ $_ -notin $keys })) {
                $Value = '{0}.{1}.{2}.{3}' -f $Value.major, $Value.minor, $Value.build, $Value.revision
            }
            elseif ($keys -match $dynamicKeyPattern) {
                # GUID, URL or dotted keys differ per app, so keep the object as a single JSON column.
                $Value = Hide-SasSignature ($Value | ConvertTo-Json -Depth 20 -Compress)
            }
            else {
                foreach ($property in $properties) {
                    Add-FlatColumn -Row $Row -Name ($Name + (ConvertTo-PascalCase $property.Name)) -Value $property.Value
                }
                return
            }
        }
        elseif ($Value -is [array]) {
            if ($Value.Count -eq 0) { $Value = $null }
            elseif ($Value.Where({ $_ -is [System.Management.Automation.PSCustomObject] }).Count -eq 0) {
                $Value = @(foreach ($item in $Value) { ConvertTo-CellValue $item }) -join '; '
            }
            else { $Value = Hide-SasSignature ($Value | ConvertTo-Json -Depth 20 -Compress) }
        }
        elseif ($null -ne $Value) { $Value = ConvertTo-CellValue $Value }

        if ($Row.Contains($Name)) { $Name = "Api$Name" }
        $Row[$Name] = $Value
    }

    $summarizedProperties = 'displayName', 'environment', 'permissions', 'commitMessage', 'connectionReferences', 'databaseReferences'

    function ConvertTo-CanvasAppRow {
        param ($App, $EnvironmentInfo)
        $p = $App.properties
        $permissions = @(@($p.permissions).Where({ $_ }))
        $roles = @($permissions.properties.roleName)
        # CanView is view-only; Owner, CanEdit (Co-owner in the maker portal) and any other role are elevated.
        $myRole = @('Owner', 'CanEdit').Where({ $_ -in $roles }, 'First')[0] ??
            $roles.Where({ $_ -and $_ -ne 'CanView' }, 'First')[0] ?? $roles[0]

        # The first three columns match "pac canvas list". These cheap columns allow filtering before full flattening.
        [ordered]@{
            Name            = $p.displayName
            CreatedBy       = $p.createdBy.displayName
            ModifiedOn      = if ($p.lastModifiedTime) { ([datetime]$p.lastModifiedTime).ToLocalTime().ToString('d') }
            CommitMessage   = $p.commitMessage
            MyRole          = $myRole
            MyPermissions   = @(foreach ($permission in $permissions) { '{0} ({1})' -f $permission.properties.roleName, $permission.properties.principal.type }) -join '; '
            AppId           = $App.name
            EnvironmentName = $EnvironmentInfo.Name
            EnvironmentId   = $EnvironmentInfo.Id
            EnvironmentUrl  = $EnvironmentInfo.Url
        }
    }

    function Add-CanvasAppDetail {
        param ([System.Collections.Specialized.OrderedDictionary]$Row, $App)
        $p = $App.properties
        $connections = @(if ($p.connectionReferences) { $p.connectionReferences.PSObject.Properties.Value })
        $databases = @(if ($p.databaseReferences) { $p.databaseReferences.PSObject.Properties })

        $Row.Connectors = Join-Unique @(foreach ($connection in $connections) { '{0} [{1}]' -f $connection.displayName, $connection.apiTier })
        $Row.ConnectorIds = Join-Unique @(foreach ($connection in $connections) { ($connection.id -split '/')[-1] })
        $Row.ConnectorDataSources = Join-Unique @(foreach ($connection in $connections) { $connection.dataSources })
        $Row.ConnectorDataSets = Join-Unique @(foreach ($connection in $connections) { if ($connection.dataSets) { $connection.dataSets.PSObject.Properties.Name } })
        $Row.DataverseEnvironments = Join-Unique @($databases.Name)
        $Row.DataverseTables = Join-Unique @(
            foreach ($database in $databases) {
                if ($database.Value.dataSources) {
                    foreach ($table in $database.Value.dataSources.PSObject.Properties) { if ($table.Value.logicalName) { $table.Value.logicalName } else { $table.Name } }
                }
            }
        )

        # Every other field the API returns becomes its own column.
        foreach ($property in $App.PSObject.Properties) {
            if ($property.Name -notin 'name', 'properties') { Add-FlatColumn -Row $Row -Name (ConvertTo-PascalCase $property.Name) -Value $property.Value }
        }
        foreach ($property in $p.PSObject.Properties) {
            if ($property.Name -notin $summarizedProperties) { Add-FlatColumn -Row $Row -Name (ConvertTo-PascalCase $property.Name) -Value $property.Value }
        }
        $Row.Remove('CreatedByDisplayName')
    }

    function Get-CanvasAppsFromPacList {
        param ([string]$Environment)
        $pacArgs = @('canvas', 'list')
        if ($Environment) { $pacArgs += '--environment', $Environment }
        $lines = @(Invoke-Pac $pacArgs)
        $header = $lines | Where-Object { $_ -match '^Name\s+Created by\s+Modified on' } | Select-Object -First 1
        if (-not $header) { throw "Unexpected 'pac canvas list' output: no column header found." }

        # pac pads each column to a fixed width, so the header positions locate every value.
        $createdByStart = $header.IndexOf('Created by')
        $modifiedOnStart = $header.IndexOf('Modified on')
        foreach ($line in $lines | Select-Object -Skip ([array]::IndexOf($lines, $header) + 1)) {
            if ($line.Length -le $modifiedOnStart) { continue }
            [ordered]@{
                Name       = $line.Substring(0, $createdByStart).Trim()
                CreatedBy  = $line.Substring($createdByStart, $modifiedOnStart - $createdByStart).Trim()
                ModifiedOn = $line.Substring($modifiedOnStart).Trim()
            }
        }
    }

    if (-not (Get-Command pac -CommandType Application -ErrorAction SilentlyContinue)) {
        throw 'Power Platform CLI (pac) was not found on PATH. Install it from https://aka.ms/PowerPlatformCLI.'
    }

    # -ElevatedOnly searches every app unless a SearchString is passed explicitly.
    if ($ElevatedOnly -and -not $PSBoundParameters.ContainsKey('SearchString')) { $SearchString = '' }

    try {
        Write-Verbose 'Resolving the environment from the active pac auth profile...'
        $environmentInfo = Get-PacEnvironment -Environment $Environment
        Write-Verbose 'Requesting a Power Platform API token with pac auth token...'
        $access = Get-PacApiAccess

        # Environment API hosts split the hex environment ID before its last 2 chars (public cloud) or last char (sovereign clouds).
        $hexId = $environmentInfo.Id.ToLowerInvariant().Replace('-', '')
        $suffixLength = if ($access.ApiHost -eq 'api.powerplatform.com') { 2 } else { 1 }
        $apiBase = 'https://{0}.{1}.environment.{2}' -f $hexId.Substring(0, $hexId.Length - $suffixLength), $hexId.Substring($hexId.Length - $suffixLength), $access.ApiHost

        # Same request "pac canvas list" makes; the response holds every field for each app.
        $uri = "$apiBase/powerapps/apps?api-version=1&`$filter=classification eq 'SharedWithMeApps'"
        if ($access.UserObjectId) { $uri += "&`$expand=permissions(`$filter=maxAssignedTo('$($access.UserObjectId)'))" }

        $rows = [System.Collections.Generic.List[object]]::new()
        while ($uri) {
            Write-Verbose "GET $uri"
            $page = Invoke-RestMethod -Uri $uri -Authentication Bearer -Token $access.Token -ErrorAction Stop
            foreach ($app in $page.value) {
                $row = ConvertTo-CanvasAppRow -App $app -EnvironmentInfo $environmentInfo
                if ($ElevatedOnly -and (-not $row.MyRole -or $row.MyRole -eq 'CanView')) { continue }
                if ($SearchString -and $row.Contains($SearchColumn) -and "$($row[$SearchColumn])" -notlike "*$SearchString*") { continue }
                Add-CanvasAppDetail -Row $row -App $app
                $rows.Add($row)
            }
            $uri = if ($page.nextLink) { $page.nextLink } else { $page.'@odata.nextLink' }
        }
    }
    catch {
        if ($ElevatedOnly) { throw "-ElevatedOnly needs your app permissions from the Power Platform API, which failed: $($_.Exception.Message)" }
        Write-Warning "Full app details are unavailable ($($_.Exception.Message)). Falling back to the 3 columns from 'pac canvas list'."
        $rows = @(Get-CanvasAppsFromPacList -Environment $Environment)
    }

    $allColumns = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($row in $rows) { foreach ($key in $row.Keys) { [void]$allColumns.Add($key) } }
    if ($rows.Count -gt 0 -and -not $allColumns.Contains($SearchColumn)) {
        throw "Unknown SearchColumn '$SearchColumn'. Available columns: $(($allColumns | Sort-Object) -join ', ')"
    }

    $filtered = @(
        if ([string]::IsNullOrEmpty($SearchString)) { $rows }
        else { $rows | Where-Object { "$($_[$SearchColumn])" -like "*$SearchString*" } }
    )

    # Emit the union of every column found on the matching apps so all objects share one shape.
    $columns = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($row in $filtered) { foreach ($key in $row.Keys) { if ($seen.Add($key)) { $columns.Add($key) } } }

    foreach ($row in $filtered | Sort-Object { $_['Name'] }) {
        $result = [ordered]@{}
        foreach ($column in $columns) { $result[$column] = $row[$column] }
        [pscustomobject]$result
    }
}

# Dot-sourcing only loads the function; running the script (e.g. from the desktop shortcut) also executes it.
if ($MyInvocation.InvocationName -eq '.') {
    Write-Host 'Get-FilteredCanvasApps is loaded. Run Get-Help Get-FilteredCanvasApps for usage.' -ForegroundColor Green
    return
}

# -ElevatedOnly searches every app unless a SearchString is passed explicitly.
$effectiveSearch = if ($ElevatedOnly -and -not $PSBoundParameters.ContainsKey('SearchString')) { '' } else { $SearchString }
$criteria = @(
    if ($effectiveSearch) { "$SearchColumn matches '$effectiveSearch'" }
    if ($ElevatedOnly) { 'my access is above view-only (Owner, CanEdit/Co-owner, ...)' }
) -join ' and '
$where = if ($criteria) { " where $criteria" } else { '' }

Write-Host "Querying Power Platform canvas apps$where..." -ForegroundColor Cyan

try {
    $global:FilteredCanvasApps = @(Get-FilteredCanvasApps -SearchString $effectiveSearch -SearchColumn $SearchColumn -Environment $Environment -ElevatedOnly:$ElevatedOnly -ErrorAction Stop)
    $apps = $global:FilteredCanvasApps

    if ($apps.Count -eq 0) {
        Write-Host "No canvas apps found$where." -ForegroundColor Yellow
    }
    else {
        $columnCount = @($apps[0].PSObject.Properties).Count
        Write-Host "`nAll $columnCount columns for each app:" -ForegroundColor Green
        $apps | Format-List -Property * | Out-Host

        # CreatedBy is only worth a summary column when the results span more than one creator.
        $summaryColumns = 'Name', 'MyRole', 'ModifiedOn', 'CommitMessage', 'CreatedBy', 'AppId', 'Status', 'SharedUsersCount', 'SharedGroupsCount' |
            Where-Object { $apps[0].PSObject.Properties[$_] -and ($_ -ne 'CreatedBy' -or @($apps.CreatedBy | Sort-Object -Unique).Count -gt 1) }
        $widths = [ordered]@{}
        $consoleWidth = try { $Host.UI.RawUI.BufferSize.Width } catch { 0 }
        if ($consoleWidth -lt 80) { $consoleWidth = 120 }
        foreach ($column in $summaryColumns) {
            $widths[$column] = [math]::Max($column.Length, [int]($apps.ForEach({ "$($_.$column)".Length }) | Measure-Object -Maximum).Maximum)
        }
        if ($widths.Contains('CommitMessage')) {
            # Long commit messages wrap in the space left by the key columns; Status and share counts follow only if they fit.
            $otherWidth = 0
            foreach ($column in $widths.Keys) { if ($column -in 'Name', 'MyRole', 'ModifiedOn', 'CreatedBy', 'AppId') { $otherWidth += $widths[$column] + 1 } }
            $widths['CommitMessage'] = [math]::Min($widths['CommitMessage'], [math]::Max(40, $consoleWidth - $otherWidth - 1))
        }
        # Keep whole columns only; Format-Table would otherwise squeeze the last one into a sliver.
        $usedWidth = -1
        $tableColumns = foreach ($column in @($widths.Keys)) {
            $usedWidth += $widths[$column] + 1
            if ($usedWidth -ge $consoleWidth -and $column -notin 'Name', 'MyRole', 'ModifiedOn', 'CommitMessage') { break }
            @{ Expression = $column; Width = $widths[$column] }
        }
        Write-Host 'Summary:' -ForegroundColor Green
        $apps | Format-Table -Property $tableColumns -Wrap | Out-Host
        Write-Host "Found $($apps.Count) canvas app(s)$where ($columnCount columns each)." -ForegroundColor Green
    }
    Write-Host 'Results are saved in $FilteredCanvasApps (e.g. $FilteredCanvasApps | Out-GridView). Run Get-FilteredCanvasApps -SearchString <text> -SearchColumn <column> [-ElevatedOnly] for another search.' -ForegroundColor DarkGray
}
catch {
    Write-Host "CLI-FilterCanvasApps failed: $($_.Exception.Message)" -ForegroundColor Red
}

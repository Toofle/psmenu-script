<#
.SYNOPSIS
Builds the HTTP headers required for Azure DevOps API authentication.

.DESCRIPTION
This function retrieves the Azure DevOps organization URL and personal access token
from environment variables, creates a base64-encoded authorization token, and returns
a hashtable with the Authorization header (set to 'Basic <token>') and Accept header
(set to 'application/json').

.OUTPUT
System.Collections.Hashtable
Returns a hashtable containing Authorization and Accept headers.
#>
function Get-AzureDevOpsHeaders {
    if (-not $env:AZDO_ORG_URL) {
        throw "Environment variable AZDO_ORG_URL is not set. Update env.ps1 with your Azure DevOps organization URL."
    }
    if (-not $env:AZDO_PAT) {
        throw "Environment variable AZDO_PAT is not set. Update env.ps1 with your Azure DevOps personal access token."
    }

    $token = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes(":$($env:AZDO_PAT)"))
    return @{
        Authorization = "Basic $token"
        Accept = "application/json"
    }
}

<#
.SYNOPSIS
Normalizes the Azure DevOps organization URL by removing trailing slashes.

.DESCRIPTION
This function takes an Azure DevOps organization URL as input and strips any trailing
forward slashes from the end of the string. This ensures consistent URL formatting for
API requests.

.PARAMETER Url
The organization URL to normalize.

.OUTPUT
System.String
Returns the normalized organization URL.
#>
function Normalize-OrgUrl {
    param([string]$Url)
    return $Url.TrimEnd('/')
}

<#
.SYNOPSIS
Invokes an Azure DevOps REST API endpoint.

.DESCRIPTION
This function makes an HTTP request to the specified Azure DevOps API endpoint using the
provided relative path and HTTP method (GET, POST, etc.). It includes authentication
headers and returns the API response as a PowerShell object. If a body is provided,
it is converted to JSON format.

.PARAMETER RelativePath
The relative Azure DevOps API path to call.

.PARAMETER Method
The HTTP method to use for the request.

.PARAMETER Body
The request body object to serialize to JSON, when applicable.

.OUTPUT
System.Object
Returns the response object from Invoke-RestMethod.
#>
function Invoke-AzureDevOpsApi {
    param(
        [string]$RelativePath,
        [string]$Method = 'GET',
        $Body = $null
    )

    $orgUrl = Normalize-OrgUrl -Url $env:AZDO_ORG_URL
    $headers = Get-AzureDevOpsHeaders
    $uri = "$orgUrl/$RelativePath"

    if ($Body -ne $null) {
        return Invoke-RestMethod -Uri $uri -Method $Method -Headers $headers -ContentType 'application/json' -Body ($Body | ConvertTo-Json -Depth 10)
    }
    return Invoke-RestMethod -Uri $uri -Method $Method -Headers $headers
}

<#
.SYNOPSIS
Displays a selection menu with the specified title and items.

.DESCRIPTION
This function clears the console screen, displays a title and a numbered list of
items, and shows the currently selected item in white. It also provides navigation
instructions and key mappings for up/down selection and select/cancel actions.

.PARAMETER Title
The title text to display at the top of the selection menu.

.PARAMETER Items
An array of item labels to display in the menu.

.PARAMETER SelectedIndex
The zero-based index of the currently selected item.

.OUTPUT
None
#>
function Show-SelectionMenu {
    param(
        [string]$Title,
        [string[]]$Items,
        [int]$SelectedIndex = 0
    )

    cls
    Write-Host " Aurora Script Nexus " -ForegroundColor Cyan
    Write-Host " $Title" -ForegroundColor Green
    Write-Host ("-" * 48) -ForegroundColor DarkGray

    for ($i = 0; $i -lt $Items.Count; $i++) {
        if ($i -eq $SelectedIndex) {
            Write-Host " > $($Items[$i]) " -BackgroundColor White -ForegroundColor Black
        } else {
            Write-Host "   $($Items[$i])"
        }
    }

    Write-Host ("`n" + ("-" * 48)) -ForegroundColor DarkGray
    Write-Host " [w] Up  [s] Down  [r] Select  [q] Cancel " -BackgroundColor DarkGray
}
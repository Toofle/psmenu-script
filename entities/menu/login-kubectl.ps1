$ErrorActionPreference = 'Stop'

<#
.SYNOPSIS
    Displays a numbered menu and prompts the user to select an option.

.DESCRIPTION
    Presents a list of options to the user and repeatedly prompts for a valid selection until a valid option
    is chosen or the user quits. Returns the zero-based index of the selected option.

.PARAMETER Prompt
    The text to display when prompting the user for input.

.PARAMETER Options
    An array of strings representing the menu options to display.

.OUTPUT
    System.Int32 or $null
    Returns the zero-based index of the selected option, or $null if the user quits.
#>
function Select-Option {
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Prompt,
        [ValidateNotNullOrEmpty()]
        [string[]]$Options
    )

    for ($i = 0; $i -lt $Options.Count; $i++) {
        Write-Host "[$($i + 1)] $($Options[$i])"
    }

    while ($true) {
        $selection = Read-Host "$Prompt (1-$($Options.Count), q=quit)"
        if ($selection -eq 'q') {
            return $null
        }

        if ([int]::TryParse($selection, [ref]$index) -and $index -ge 1 -and $index -le $Options.Count) {
            return $index - 1
        }

        Write-Host 'Invalid selection. Please enter a number from the list or q to quit.' -ForegroundColor Yellow
    }
}

<#
.SYNOPSIS
    Imports required Azure PowerShell modules and authenticates to Azure.

.DESCRIPTION
    Loads the Az.Accounts and Az.Aks Azure PowerShell modules, then prompts the user to authenticate
    to Azure using an interactive login. Throws an exception if modules cannot be loaded or authentication fails.

.OUTPUT
    None
    This function performs a side effect (authentication) and does not return a value.
#>
function Import-AzModulesAndConnect {
    try {
        Import-Module Az.Accounts | Out-Null
        Import-Module Az.Aks | Out-Null
    } catch {
        throw 'Unable to load required Az modules. Install Az and ensure Az.Accounts and Az.Aks are available.'
    }

    Write-Host 'Connecting to Azure...' -ForegroundColor Cyan
    Connect-AzAccount | Out-Null
}

<#
.SYNOPSIS
    Verifies that the Azure CLI (az command) is available in the system PATH.

.DESCRIPTION
    Checks if the Azure CLI command-line tool is installed and accessible. Throws an exception if the
    az command is not found.

.OUTPUT
    None
    This function performs a validation and does not return a value. It throws an exception if validation fails.
#>
function Assert-AzureCli {
    if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
        throw 'Azure CLI not found. Install Azure CLI and make sure the az command is available in your PATH.'
    }
}

<#
.SYNOPSIS
    Displays a list of Azure subscriptions and prompts the user to select one.

.DESCRIPTION
    Retrieves all Azure subscriptions available to the authenticated user, displays them in a numbered menu,
    and returns the selected subscription object. Returns $null if the user cancels the selection.

.OUTPUT
    Microsoft.Azure.Commands.Profile.Models.PSAzureSubscription or $null
    Returns the selected subscription object, or $null if the user cancels.
#>
function Get-SubscriptionSelection {
    $subscriptions = Get-AzSubscription | Sort-Object Name
    if (-not $subscriptions) {
        throw 'No Azure subscriptions found for the signed-in account.'
    }

    $options = $subscriptions | ForEach-Object { "{0} ({1})" -f $_.Name, $_.Id }
    $selected = Select-Option -Prompt 'Select Azure subscription' -Options $options
    if ($null -eq $selected) {
        return $null
    }

    return $subscriptions[$selected]
}

<#
.SYNOPSIS
    Displays a list of resource groups in the specified subscription and prompts the user to select one.

.DESCRIPTION
    Sets the Azure context to the specified subscription, retrieves all resource groups, displays them
    in a numbered menu, and returns the selected resource group object. Returns $null if the user cancels.

.PARAMETER SubscriptionId
    The Azure subscription ID to query for resource groups.

.OUTPUT
    Microsoft.Azure.Commands.ResourceManager.Models.PSResourceGroup or $null
    Returns the selected resource group object, or $null if the user cancels.
#>
function Get-ResourceGroupSelection {
    param(
        [ValidateNotNullOrEmpty()]
        [string]$SubscriptionId
    )

    Set-AzContext -Subscription $SubscriptionId | Out-Null
    $resourceGroups = Get-AzResourceGroup | Sort-Object ResourceGroupName
    if (-not $resourceGroups) {
        throw 'No resource groups found in the selected subscription.'
    }

    $options = $resourceGroups | ForEach-Object { $_.ResourceGroupName }
    $selected = Select-Option -Prompt 'Select resource group' -Options $options
    if ($null -eq $selected) {
        return $null
    }

    return $resourceGroups[$selected]
}

<#
.SYNOPSIS
    Displays a list of AKS clusters in the specified resource group and prompts the user to select one.

.DESCRIPTION
    Retrieves all Azure Kubernetes Service (AKS) clusters in the specified resource group, displays them
    in a numbered menu, and returns the selected cluster object. Returns $null if the user cancels.

.PARAMETER ResourceGroupName
    The name of the Azure resource group containing the AKS clusters.

.OUTPUT
    Microsoft.Azure.Commands.Aks.Models.PSKubernetesCluster or $null
    Returns the selected AKS cluster object, or $null if the user cancels.
#>
function Get-AksClusterSelection {
    param(
        [ValidateNotNullOrEmpty()]
        [string]$ResourceGroupName
    )

    $aksClusters = Get-AzAks -ResourceGroupName $ResourceGroupName | Sort-Object Name
    if (-not $aksClusters) {
        throw "No AKS clusters found in resource group '$ResourceGroupName'."
    }

    $options = $aksClusters | ForEach-Object { $_.Name }
    $selected = Select-Option -Prompt 'Select AKS cluster' -Options $options
    if ($null -eq $selected) {
        return $null
    }

    return $aksClusters[$selected]
}

<#
.SYNOPSIS
    Orchestrates the complete workflow to configure kubectl for an AKS cluster.

.DESCRIPTION
    Guides the user through the entire process of authenticating to Azure, selecting a subscription,
    resource group, and AKS cluster, then configures kubectl with the credentials for the selected cluster.
    Handles errors gracefully and provides colored status messages throughout the process.

.OUTPUT
    None
    This function performs a side effect (kubectl configuration) and does not return a value.
#>
function Start-AksKubectlLogin {
    try {
        Import-AzModulesAndConnect
        Assert-AzureCli

        $subscription = Get-SubscriptionSelection
        if (-not $subscription) {
            Write-Host 'Subscription selection canceled.' -ForegroundColor Yellow
            return
        }

        Write-Host "Setting context to subscription '$($subscription.Name)'..." -ForegroundColor Cyan
        $resourceGroup = Get-ResourceGroupSelection -SubscriptionId $subscription.Id
        if (-not $resourceGroup) {
            Write-Host 'Resource group selection canceled.' -ForegroundColor Yellow
            return
        }

        Write-Host "Listing AKS clusters in resource group '$($resourceGroup.ResourceGroupName)'..." -ForegroundColor Cyan
        $cluster = Get-AksClusterSelection -ResourceGroupName $resourceGroup.ResourceGroupName
        if (-not $cluster) {
            Write-Host 'AKS cluster selection canceled.' -ForegroundColor Yellow
            return
        }

        Write-Host "Fetching kubectl credentials for cluster '$($cluster.Name)'..." -ForegroundColor Cyan
        $azResult = az aks get-credentials --resource-group $($resourceGroup.ResourceGroupName) --name $($cluster.Name) --overwrite-existing 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "az aks get-credentials failed: $azResult"
        }

        Write-Host "kubectl is now configured for AKS cluster '$($cluster.Name)'." -ForegroundColor Green
    } catch {
        Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
    }
}

Start-AksKubectlLogin

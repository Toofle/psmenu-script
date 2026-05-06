<#
.SYNOPSIS
Interactive Kubernetes CLI Menu Module
.DESCRIPTION
Replaces folder/JSON navigation with live kubectl data.
Flow: Namespaces -> Resource Types -> Instances -> Actions (YAML/JSON/Logs)
.REQUIRES
kubectl installed and configured in PATH
.EXAMPLE
Import-Module ./K8sMenu.psm1
Start-K8sMenu
#>

#region Aurora UI (Provided)
function Render-MenuItem {
    param(
        [Parameter(Mandatory)] [int]$Index,
        [Parameter(Mandatory)] [string]$Text,
        [bool]$Selected = $false
    )
    $lineText = if ($Selected) { " > $Text " } else { "   $Text" }
    $lineText = $lineText.PadRight([Console]::WindowWidth - 1)
    [Console]::SetCursorPosition(0, $script:MenuStartLine + $Index)
    if ($Selected) {
        [Console]::BackgroundColor = 'White'
        [Console]::ForegroundColor = 'Black'
    } else {
        [Console]::ResetColor()
        [Console]::ForegroundColor = 'Gray'
    }
    [Console]::Write($lineText)
    [Console]::ResetColor()
}

function Show-AuroraMenu {
    param(
        [Parameter(Mandatory)] [string[]]$Items,
        [int]$SelectedIndex = 0
    )
    $script:MenuStartLine = 5
    [Console]::CursorVisible = $false
    [Console]::Clear()

    [Console]::ForegroundColor = 'Cyan'; WriteLine ' Aurora Kubernetes Menu '
    [Console]::ForegroundColor = 'White'; Write  ' host:      '
    [Console]::ForegroundColor = 'Yellow'; WriteLine $env:COMPUTERNAME
    [Console]::ForegroundColor = 'White'; Write  ' user:      '
    [Console]::ForegroundColor = 'Yellow'; WriteLine $env:USERNAME
    [Console]::ForegroundColor = 'DarkGray'; WriteLine ('-' * 42)
    [Console]::ForegroundColor = 'Green'; WriteLine ' COMMAND'; ResetColor

    for ($i = 0; $i -lt $Items.Count; $i++) {
        Render-MenuItem -Index $i -Text $Items[$i] -Selected ($i -eq $SelectedIndex)
    }

    [Console]::SetCursorPosition(0, $script:MenuStartLine + $Items.Count)
    [Console]::ForegroundColor = 'DarkGray'; WriteLine ('-' * 42)
    ResetColor
    WriteLine ' [w] Up  [s] Down  [r] Select  [q] Quit '
}

function Set-MenuSelection {
    param([Parameter(Mandatory)] [string[]]$Items, [int]$OldIndex, [int]$NewIndex)
    if ($OldIndex -ge 0 -and $OldIndex -lt $Items.Count) { Render-MenuItem -Index $OldIndex -Text $Items[$OldIndex] -Selected $false }
    if ($NewIndex -ge 0 -and $NewIndex -lt $Items.Count) { Render-MenuItem -Index $NewIndex -Text $Items[$NewIndex] -Selected $true }
}

function Get-MenuInput { return [Console]::ReadKey($true).KeyChar }
#endregion

#region Kubernetes Data Helpers
function Test-Kubectl {
    return Get-Command kubectl -ErrorAction SilentlyContinue
}

function Get-K8sNamespaces {
    $out = & kubectl get namespaces -o custom-columns=NAME:.metadata.name --no-headers 2>$null
    return ($out | Where-Object { $_ -and $_ -ne 'NAME' -and $_ -ne 'default' })
}

function Get-K8sResourceTypes {
    return @(
        'pods', 'deployments', 'replicasets', 'services', 'configmaps',
        'secrets', 'statefulsets', 'daemonsets', 'horizontalpodautoscalers',
        'networkpolicies', 'ingresses', 'persistentvolumeclaims'
    )
}

function Get-K8sInstances {
    param([string]$ResourceType, [string]$Namespace)
    $out = & kubectl get $ResourceType -n $Namespace -o name --no-headers 2>$null
    return ($out | ForEach-Object { $_.Split('/')[-1] } | Where-Object { $_ })
}

function Show-K8sOutput {
    param([string]$Command, [string]$Description)
    [Console]::Clear()
    [Console]::ForegroundColor = 'Cyan'; WriteLine "$Description"; ResetColor
    [Console]::ForegroundColor = 'DarkGray'; WriteLine ('-' * 40); ResetColor
    
    $errors = @()
    & $Command 2>$errors
    if ($errors.Count -gt 0) {
        [Console]::ForegroundColor = 'Red'; WriteLine "Error: $($errors -join "`n")"; ResetColor
    }
    
    [Console]::ForegroundColor = 'DarkGray'; WriteLine "`n" + ('-' * 40); ResetColor
    WriteLine 'Press any key to return...'
    [void][Console]::ReadKey($true)
}
#endregion

#region Main Menu Engine
function Start-K8sMenu {
    if (-not (Test-Kubectl)) {
        [Console]::ForegroundColor = 'Red'
        WriteLine "kubectl not found in PATH. Please install and configure it first."
        ResetColor; exit 1
    }

    # Context object passed between levels
    $ctx = [PSCustomObject]@{
        Namespace = $null
        Type = $null
        Name = $null
        Level = 1
    }

    $selectedIndex = 0
    $needsRedraw = $true

    while ($true) {
        $menuItems = @()

        switch ($ctx.Level) {
            1 { # Namespaces
                $namespaces = Get-K8sNamespaces
                $menuItems = $namespaces | ForEach-Object {
                    [PSCustomObject]@{
                        Name = $_
                        Command = { param($c, $val) $c.Namespace = $val; $c.Level = 2 }
                    }
                }
            }
            2 { # Resource Types
                $types = Get-K8sResourceTypes
                $menuItems = $types | ForEach-Object {
                    [PSCustomObject]@{
                        Name = $_
                        Command = { param($c, $val) $c.Type = $val; $c.Level = 3 }
                    }
                }
            }
            3 { # Instances
                $instances = Get-K8sInstances -ResourceType $ctx.Type -Namespace $ctx.Namespace
                $menuItems = $instances | ForEach-Object {
                    [PSCustomObject]@{
                        Name = $_
                        Command = { param($c, $val) $c.Name = $val; $c.Level = 4 }
                    }
                }
            }
            4 { # Actions
                $menuItems = @(
                    [PSCustomObject]@{ Name = 'View YAML'; Command = { param($c) Show-K8sOutput -Command "kubectl get $($c.Type) $($c.Name) -n $($c.Namespace) -o yaml" -Description "YAML Output" } },
                    [PSCustomObject]@{ Name = 'View JSON'; Command = { param($c) Show-K8sOutput -Command "kubectl get $($c.Type) $($c.Name) -n $($c.Namespace) -o json" -Description "JSON Output" } },
                    [PSCustomObject]@{ Name = 'View Logs'; Command = { param($c) Show-K8sOutput -Command "kubectl logs $($c.Name) -n $($c.Namespace)" -Description "Pod Logs" } }
                )
                # Hide Logs if not a Pod
                $menuItems = $menuItems | Where-Object { -not ($_.Name -eq 'View Logs' -and $ctx.Type -ne 'pods') }
                $menuItems += [PSCustomObject]@{ Name = 'Back'; Command = { $ctx.Level-- } }
            }
        }

        if ($ctx.Level -gt 1) {
            $menuItems = [PSCustomObject]@{ Name = '..'; Command = { $ctx.Level-- } } + $menuItems
        }

        if ($menuItems.Count -eq 0) {
            Show-AuroraMenu -Items @('No results found. [r] refresh / [q] quit') -SelectedIndex 0
            $key = Get-MenuInput
            if ($key -eq 'r') { $needsRedraw = $true; continue }
            elseif ($key -eq 'q') { [Console]::Clear; exit 0 }
            elseif ($ctx.Level -gt 1) { $ctx.Level--; $needsRedraw = $true; continue }
            else { break }
        }

        if ($needsRedraw) {
            Show-AuroraMenu -Items $menuItems.Name -SelectedIndex $selectedIndex
            $needsRedraw = $false
        }

        $key = Get-MenuInput
        $oldSel = $selectedIndex
        switch ($key) {
            'w' { if ($selectedIndex -gt 0) { $selectedIndex--; Set-MenuSelection -Items $menuItems.Name -OldIndex $oldSel -NewIndex $selectedIndex } }
            's' { if ($selectedIndex -lt $menuItems.Count - 1) { $selectedIndex++; Set-MenuSelection -Items $menuItems.Name -OldIndex $oldSel -NewIndex $selectedIndex } }
            'r' {
                $item = $menuItems[$selectedIndex]
                if ($item.Name -eq '..') {
                    $ctx.Level--
                    $selectedIndex = 0
                    $needsRedraw = $true
                } else {
                    & $item.Command -args $ctx, $item.Name
                    $needsRedraw = $true
                }
            }
            'q' { [Console]::Clear; exit 0 }
        }
    }
}
#endregion

Export-ModuleMember -Function Start-K8sMenu

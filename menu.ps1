<#
.SYNOPSIS
Draws the interactive menu screen and highlights the selected item.

.DESCRIPTION
Clears the console and renders the Aurora menu banner, current host/user info, and menu options.
The selected menu item is displayed with a different background color.

.PARAMETER Items
An array of menu item labels to display.

.PARAMETER SelectedIndex
The zero-based index of the currently selected menu item.

.OUTPUT
None
#>
function Show-AuroraMenu {
    param(
        [Parameter(Mandatory)]
        [string[]]$Items,
        [int]$SelectedIndex = 0
    )

    cls
    Write-Host " Aurora Script Menu " -ForegroundColor Cyan
    Write-Host " host:      " -NoNewline; Write-Host $env:COMPUTERNAME -ForegroundColor Yellow
    Write-Host " user:      " -NoNewline; Write-Host $env:USERNAME -ForegroundColor Yellow
    Write-Host ("-" * 42) -ForegroundColor DarkGray

    Write-Host " COMMAND" -ForegroundColor Green
    for ($i = 0; $i -lt $Items.Count; $i++) {
        if ($i -eq $SelectedIndex) {
            Write-Host " > $($Items[$i]) " -BackgroundColor White -ForegroundColor Black
        } else {
            Write-Host "   $($Items[$i])"
        }
    }

    Write-Host ("`n" + ("-" * 42)) -ForegroundColor DarkGray
    Write-Host " [w] Up  [s] Down  [r] Run  [q] Quit " -BackgroundColor DarkGray
}

<#
.SYNOPSIS
Reads a single invisible key press from the user.

.DESCRIPTION
Captures one key press from the console without echoing it, and returns the character for menu navigation.

.OUTPUT
System.Char
Returns the character pressed by the user.
#>
function Get-MenuInput {
    return [Console]::ReadKey($true).KeyChar
}

<#
.SYNOPSIS
Loads menu items from the menu folder and optional JSON manifest.

.DESCRIPTION
Loads menu entries from a specified menu directory. If the requested menu path is the root menu folder,
it also loads structured menu items from menu.json before enumerating folder contents.

.PARAMETER MenuPath
The path to the menu directory containing menu scripts and an optional menu.json manifest.

.OUTPUT
System.Object[]
Returns an array of menu item objects.
#>
function Get-MenuItems {
    param(
        [string]$MenuPath = "$PSScriptRoot\entities\menu"
    )

    if (-not (Test-Path $MenuPath)) {
        Throw "Menu folder not found: $MenuPath"
    }

    $items = @()
    if ($MenuPath -eq (Join-Path $PSScriptRoot 'entities\menu')) {
        $jsonItems = Get-MenuItemsFromJson -MenuPath $MenuPath
        if ($jsonItems.Count -gt 0) {
            $items += $jsonItems
        }
    }

    $items += Get-MenuItemsFromFolder -MenuPath $MenuPath
    return $items
}

<#
.SYNOPSIS
Enumerates menu folders and script files inside a menu directory.

.DESCRIPTION
Retrieves child directories and PowerShell script files from the specified menu folder, then builds
menu item objects for each directory and file.

.PARAMETER MenuPath
The path to the menu directory to enumerate.

.OUTPUT
System.Object[]
Returns an array of menu item objects for directories and files.
#>
function Get-MenuItemsFromFolder {
    param(
        [Parameter(Mandatory)]
        [string]$MenuPath
    )

    $dirs = Get-ChildItem -Path $MenuPath -Directory | Sort-Object Name
    $files = Get-ChildItem -Path $MenuPath -File -Filter '*.ps1' | Sort-Object Name

    $items = @()
    foreach ($dir in $dirs) {
        $items += [PSCustomObject]@{
            Name = "$($dir.Name)/"
            IsDirectory = $true
            Children = $null
            Command = $null
            Path = $dir.FullName
        }
    }
    foreach ($file in $files) {
        $items += [PSCustomObject]@{
            Name = $file.BaseName
            IsDirectory = $false
            Children = $null
            Command = $null
            Path = $file.FullName
        }
    }

    return $items
}

<#
.SYNOPSIS
Loads menu definitions from a JSON manifest file.

.DESCRIPTION
Reads a menu.json file from the specified folder, parses it to JSON, and converts the structured
nodes into menu item objects.

.PARAMETER MenuPath
The path to the menu directory that contains menu.json.

.OUTPUT
System.Object[]
Returns an array of menu item objects defined in menu.json, or an empty array if the file is missing.
#>
function Get-MenuItemsFromJson {
    param(
        [Parameter(Mandatory)]
        [string]$MenuPath
    )

    $jsonPath = Join-Path $MenuPath 'menu.json'
    if (-not (Test-Path $jsonPath)) {
        return @()
    }

    try {
        $jsonText = Get-Content -Path $jsonPath -Raw
        $json = ConvertFrom-Json -InputObject $jsonText -ErrorAction Stop
    } catch {
        Throw "Failed to read or parse menu.json: $($_.Exception.Message)"
    }

    return ConvertTo-MenuItems -JsonNodes $json
}

<#
.SYNOPSIS
Converts JSON menu nodes into menu item objects.

.DESCRIPTION
Recursively converts JSON nodes from a menu manifest into menu item objects suitable for the
interactive menu, including nested folders and command definitions.

.PARAMETER JsonNodes
The JSON nodes representing menu entries, folders, items, and commands.

.OUTPUT
System.Object[]
Returns an array of converted menu item objects.
#>
function ConvertTo-MenuItems {
    param(
        [Parameter(Mandatory)]
        $JsonNodes
    )

    $items = @()
    if ($null -eq $JsonNodes) {
        return $items
    }

    if (-not ($JsonNodes -is [System.Collections.IEnumerable])) {
        $JsonNodes = ,$JsonNodes
    }

    foreach ($node in $JsonNodes) {
        $name = $null
        if ($node.PSObject.Properties.Name -contains 'Folder') {
            $name = $node.Folder
        } elseif ($node.PSObject.Properties.Name -contains 'MenuItem') {
            $name = $node.MenuItem
        } elseif ($node.PSObject.Properties.Name -contains 'Name') {
            $name = $node.Name
        } else {
            $name = 'Unnamed'
        }

        $children = $null
        if ($node.PSObject.Properties.Name -contains 'Items') {
            $children = ConvertTo-MenuItems -JsonNodes $node.Items
        } elseif ($node.PSObject.Properties.Name -contains 'Children') {
            $children = ConvertTo-MenuItems -JsonNodes $node.Children
        }

        $command = $null
        if ($node.PSObject.Properties.Name -contains 'Command') {
            $command = $node.Command
        }

        if ($children -ne $null) {
            $items += [PSCustomObject]@{
                Name = "$name/"
                IsDirectory = $true
                Children = $children
                Command = $command
                Path = $null
            }
        } else {
            $items += [PSCustomObject]@{
                Name = $name
                IsDirectory = $false
                Children = $null
                Command = $command
                Path = $null
            }
        }
    }

    return $items
}

<#
.SYNOPSIS
Executes the selected menu item script or command.

.DESCRIPTION
Runs the selected menu action by executing a script file if a file path is provided,
or running the configured command string. Displays errors if the action cannot be executed.

.PARAMETER FilePath
The path to the PowerShell script file to execute.

.PARAMETER Command
A command string to invoke if no file path is provided.

.OUTPUT
None
#>
function Invoke-MenuItem {
    param(
        [string]$FilePath,
        [string]$Command
    )

    if ($FilePath) {
        if (-not (Test-Path $FilePath)) {
            Write-Host "Menu action file not found: $FilePath" -ForegroundColor Red
            return
        }

        Write-Host "Running menu item: $([System.IO.Path]::GetFileNameWithoutExtension($FilePath))" -ForegroundColor Yellow
        & $FilePath
    } elseif ($Command) {
        Write-Host "Running command: $Command" -ForegroundColor Yellow
        Invoke-Expression $Command
    } else {
        Write-Host "No command or file path was provided for this menu item." -ForegroundColor Red
    }

    Write-Host "`nPress any key to return to the menu..." -ForegroundColor DarkGray
    [void][System.Console]::ReadKey($true)
}

<#
.SYNOPSIS
Starts the interactive menu loop and handles navigation.

.DESCRIPTION
Begins the menu application, loads menu items from the target folder, manages navigation state, and
dispatches execution for selected items or folder traversal.

.PARAMETER MenuPath
The root menu directory to load and display.

.OUTPUT
None
#>
function Start-Menu {
    param(
        [string]$MenuPath = "$PSScriptRoot\entities\menu"
    )

    $rootItems = Get-MenuItems -MenuPath $MenuPath
    $menuStack = @()
    $currentItems = $rootItems
    $selectedIndex = 0

    while ($true) {
        $menuItems = $currentItems
        if ($menuStack.Count -gt 0) {
            $menuItems = ,([PSCustomObject]@{
                Name = '..'
                IsDirectory = $true
                Children = $null
                Command = $null
                Path = $null
            }) + $menuItems
        }

        if ($menuItems.Count -eq 0) {
            Write-Host "No menu items found." -ForegroundColor Red
            return
        }

        Show-AuroraMenu -Items $menuItems.Name -SelectedIndex $selectedIndex
        $input = Get-MenuInput

        switch ($input) {
            'w' { if ($selectedIndex -gt 0) { $selectedIndex-- } }
            's' { if ($selectedIndex -lt $menuItems.Count - 1) { $selectedIndex++ } }
            'r' {
                $item = $menuItems[$selectedIndex]

                if ($menuStack.Count -gt 0 -and $selectedIndex -eq 0) {
                    $currentItems = $menuStack[-1]
                    $menuStack = $menuStack[0..($menuStack.Count - 2)]
                    $selectedIndex = 0
                    continue
                }

                if ($item.IsDirectory) {
                    if ($item.Children -ne $null) {
                        $menuStack += ,$currentItems
                        $currentItems = $item.Children
                        $selectedIndex = 0
                    } elseif ($item.Path) {
                        $menuStack += ,$currentItems
                        $currentItems = Get-MenuItems -MenuPath $item.Path
                        $selectedIndex = 0
                    }
                } else {
                    Invoke-MenuItem -FilePath $item.Path -Command $item.Command
                }
            }
            'q' { cls; exit 0 }
        }
    }
}

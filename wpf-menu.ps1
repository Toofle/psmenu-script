<#
.SYNOPSIS
    WPF-based interactive menu engine for Aurora Script Menu.
.DESCRIPTION
    Replaces the console-based menu with a WPF window using a dark theme.
    Supports mouse and keyboard navigation, folder traversal, and script execution.
#>

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

#region --- Menu Item Loading (reused from menu.ps1) ---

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

        if ($null -ne $children) {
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

#endregion

#region --- WPF Menu Engine ---

function Start-Menu {
    param(
        [string]$MenuPath = "$PSScriptRoot\entities\menu"
    )

    $rootItems = Get-MenuItems -MenuPath $MenuPath
    $menuStack = [System.Collections.Generic.List[object]]::new()
    $currentItems = $rootItems

    # Clean up console background
    [Console]::CursorVisible = $false
    [Console]::Clear()
    [Console]::Title = 'Aurora Script Menu (WPF)'

    # --- Theme brushes ---
    $bgDark       = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1E1E2E')
    $bgMedium     = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#2A2A3C')
    $bgLight      = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#313244')
    $bgHover      = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#45475A')
    $accentPurple = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#7C3AED')
    $accentCyan   = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#89B4FA')
    $textLight    = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#CDD6F4')
    $textMuted    = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#A6ADC8')
    $folderYellow = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F9E2AF')
    $accentGreen  = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#A6E3A1')

    # --- Build XAML ---
    [xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Aurora Script Menu" Width="520" Height="440"
        Background="#1E1E2E" WindowStartupLocation="CenterScreen"
        ResizeMode="NoResize" FontFamily="Segoe UI">
    <Grid Margin="16">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- Header -->
        <StackPanel Grid.Row="0" Margin="0,0,0,12">
            <TextBlock Text="★ Aurora Script Menu" FontSize="20" FontWeight="Bold"
                       Foreground="#89B4FA" Margin="0,0,0,8"/>
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="70"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <TextBlock Grid.Row="0" Grid.Column="0" Text="host:" Foreground="#A6ADC8" FontSize="12"/>
                <TextBlock Grid.Row="0" Grid.Column="1" Text="$($env:COMPUTERNAME)" Foreground="#F9E2AF" FontSize="12"/>
                <TextBlock Grid.Row="1" Grid.Column="0" Text="user:" Foreground="#A6ADC8" FontSize="12"/>
                <TextBlock Grid.Row="1" Grid.Column="1" Text="$($env:USERNAME)" Foreground="#F9E2AF" FontSize="12"/>
            </Grid>
        </StackPanel>

        <Separator Grid.Row="1" Background="#45475A" Margin="0,0,0,8"/>

        <!-- ListBox -->
        <Border Grid.Row="2" Background="#2A2A3C" CornerRadius="6"
                BorderBrush="#45475A" BorderThickness="1" Margin="0,0,0,12">
            <ListBox Name="MenuListBox"
                     Background="Transparent" BorderThickness="0"
                     Foreground="#CDD6F4" FontSize="14"
                     ScrollViewer.HorizontalScrollBarVisibility="Disabled">
                <ListBox.ItemTemplate>
                    <DataTemplate>
                        <TextBlock Name="ItemText" Padding="8,6" Text="{Binding Name}">
                            <TextBlock.Style>
                                <Style TargetType="TextBlock">
                                    <Style.Triggers>
                                        <DataTrigger Binding="{Binding IsDirectory}" Value="True">
                                            <Setter Property="Foreground" Value="#F9E2AF"/>
                                        </DataTrigger>
                                        <DataTrigger Binding="{Binding IsDirectory}" Value="False">
                                            <Setter Property="Foreground" Value="#CDD6F4"/>
                                        </DataTrigger>
                                    </Style.Triggers>
                                </Style>
                            </TextBlock.Style>
                        </TextBlock>
                    </DataTemplate>
                </ListBox.ItemTemplate>
            </ListBox>
        </Border>

        <!-- Buttons -->
        <Grid Grid.Row="3">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <Button Name="BtnRun" Grid.Column="0" Content="▶ Run" Margin="0,0,8,0"
                    Background="#7C3AED" Foreground="White" FontWeight="SemiBold"
                    Padding="16,8" BorderThickness="0" Cursor="Hand"
                    HorizontalAlignment="Left"/>
            <Button Name="BtnBack" Grid.Column="1" Content="◀ Back" Margin="0,0,8,0"
                    Background="#313244" Foreground="#CDD6F4"
                    Padding="12,8" BorderThickness="0" Cursor="Hand"/>
            <Button Name="BtnRefresh" Grid.Column="2" Content="↻ Refresh"
                    Background="#313244" Foreground="#CDD6F4"
                    Padding="12,8" BorderThickness="0" Cursor="Hand"/>
        </Grid>
    </Grid>
</Window>
"@

    $reader = [System.Xml.XmlNodeReader]::new($xaml)
    $window = [System.Windows.Markup.XamlReader]::Load($reader)

    # --- Grab controls ---
    $listBox     = $window.FindName('MenuListBox')
    $btnRun      = $window.FindName('BtnRun')
    $btnBack     = $window.FindName('BtnBack')
    $btnRefresh  = $window.FindName('BtnRefresh')

    # --- State ---
    $state = [PSCustomObject]@{
        CurrentItems = $currentItems
        MenuStack    = $menuStack
        Window       = $window
    }

    # --- Populate list ---
    function Update-List {
        param([object]$Items)

        $listBox.Items.Clear()

        $hasParent = $state.MenuStack.Count -gt 0
        if ($hasParent) {
            $listBox.Items.Add([PSCustomObject]@{ Name = '..'; IsDirectory = $true; Children = $null; Command = $null; Path = $null }) | Out-Null
        }

        foreach ($item in $Items) {
            $listBox.Items.Add($item) | Out-Null
        }

        if ($listBox.Items.Count -gt 0) {
            $listBox.SelectedIndex = 0
        }
    }

    # --- Navigate into item ---
    function Invoke-Selection {
        $selected = $listBox.SelectedItem
        if ($null -eq $selected) { return }

        $index = $listBox.SelectedIndex
        $hasParent = $state.MenuStack.Count -gt 0

        # ".." back entry
        if ($hasParent -and $index -eq 0) {
            $state.CurrentItems = $state.MenuStack[$state.MenuStack.Count - 1]
            $state.MenuStack.RemoveAt($state.MenuStack.Count - 1)
            Update-List -Items $state.CurrentItems
            return
        }

        if ($selected.IsDirectory) {
            if ($selected.Children -ne $null) {
                $state.MenuStack.Add($state.CurrentItems)
                $state.CurrentItems = $selected.Children
            } elseif ($selected.Path) {
                $state.MenuStack.Add($state.CurrentItems)
                $state.CurrentItems = Get-MenuItems -MenuPath $selected.Path
            }
            Update-List -Items $state.CurrentItems
        } else {
            Execute-MenuItem -FilePath $selected.Path -Command $selected.Command
        }
    }

    # --- Execute a script/command (hide window) ---
    function Execute-MenuItem {
        param(
            [string]$FilePath,
            [string]$Command
        )

        $window.Hide()

        try {
            if ($FilePath) {
                if (-not (Test-Path $FilePath)) {
                    Write-Host "Menu action file not found: $FilePath" -ForegroundColor Red
                } else {
                    Write-Host "Running: $([System.IO.Path]::GetFileNameWithoutExtension($FilePath))" -ForegroundColor Yellow
                    & $FilePath
                }
            } elseif ($Command) {
                Write-Host "Running: $Command" -ForegroundColor Yellow
                Invoke-Expression $Command
            } else {
                Write-Host "No command or file path for this menu item." -ForegroundColor Red
            }
        } catch {
            Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
        }

        Write-Host "`nPress any key to return to menu..." -ForegroundColor DarkGray
        [void][System.Console]::ReadKey($true)

        $window.Show()
        Update-List -Items $state.CurrentItems
    }

    # --- Button handlers ---
    $btnRun.Add_Click({ Invoke-Selection })
    $btnBack.Add_Click({
        if ($state.MenuStack.Count -gt 0) {
            $state.CurrentItems = $state.MenuStack[$state.MenuStack.Count - 1]
            $state.MenuStack.RemoveAt($state.MenuStack.Count - 1)
            Update-List -Items $state.CurrentItems
        }
    })
    $btnRefresh.Add_Click({
        Update-List -Items $state.CurrentItems
    })

    # --- Double-click to run ---
    $listBox.Add_MouseDoubleClick({
        if ($listBox.SelectedItem -ne $null) {
            Invoke-Selection
        }
    })

    # --- Keyboard: Enter = run, Escape = back ---
    $window.Add_KeyDown({
        param($s, $e)

        if ($e.Key -eq 'Return' -or $e.Key -eq 'Enter') {
            if ($listBox.SelectedItem -ne $null) {
                Invoke-Selection
            }
            $e.Handled = $true
        }
        elseif ($e.Key -eq 'Escape') {
            if ($state.MenuStack.Count -gt 0) {
                $state.CurrentItems = $state.MenuStack[$state.MenuStack.Count - 1]
                $state.MenuStack.RemoveAt($state.MenuStack.Count - 1)
                Update-List -Items $state.CurrentItems
            }
            $e.Handled = $true
        }
    })

    # --- ListBox keyboard navigation (Up/Down/Enter handled natively) ---
    $listBox.Add_KeyDown({
        param($s, $e)

        if ($e.Key -eq 'Enter') {
            if ($listBox.SelectedItem -ne $null) {
                Invoke-Selection
            }
            $e.Handled = $true
        }
    })

    # --- Button hover effects ---
    foreach ($btn in @($btnRun, $btnBack, $btnRefresh)) {
        $savedBg = $btn.Background
        $btn.Add_MouseEnter({
            param($s)
            $s.Background = $bgHover
        }.GetNewClosure())
        $btn.Add_MouseLeave({
            param($s)
            $s.Background = $savedBg
        }.GetNewClosure())
    }

    # --- ListBox selected item highlight ---
    $listBox.Add_SelectionChanged({
        # The default ListBox selection provides a highlight,
        # but we override with purple accent
        for ($i = 0; $i -lt $listBox.Items.Count; $i++) {
            $container = $listBox.ItemContainerGenerator.ContainerFromIndex($i)
            if ($container -ne $null) {
                $container = [System.Windows.Controls.ListBoxItem]$container
                if ($i -eq $listBox.SelectedIndex) {
                    $container.Background = $accentPurple
                    $container.Foreground = [System.Windows.Media.Brushes]::White
                } else {
                    $container.Background = [System.Windows.Media.Brushes]::Transparent
                    $container.Foreground = $textLight
                }
            }
        }
    })

    # --- Initial population ---
    Update-List -Items $state.CurrentItems

    # --- Show window ---
    [void]$window.ShowDialog()
}

#endregion

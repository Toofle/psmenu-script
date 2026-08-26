# Load environment variables before building the menu
$envFile = Join-Path $PSScriptRoot 'env.ps1'
if (Test-Path $envFile) {
    . $envFile
} else {
    Write-Host "Warning: env.ps1 not found. Create it in the project root to define Azure DevOps variables." -ForegroundColor Yellow
}

# Load the WPF menu engine
. "$PSScriptRoot\wpf-menu.ps1"

# Point to the menu folder and start the interactive launcher
$menuFolder = Join-Path $PSScriptRoot 'entities\menu'
Start-Menu -MenuPath $menuFolder

# Creates a desktop shortcut that runs the maintenance on demand.
# Run once:  powershell -ExecutionPolicy Bypass -File .\create-shortcut.ps1

$ErrorActionPreference = 'Stop'

$launcher = Join-Path $PSScriptRoot 'run-maintenance.cmd'
if (-not (Test-Path -LiteralPath $launcher)) {
    throw "Launcher not found: $launcher"
}

$desktop = [Environment]::GetFolderPath('Desktop')
if (-not $desktop -or -not (Test-Path -LiteralPath $desktop)) {
    throw "Could not resolve the Desktop folder."
}

$lnkPath = Join-Path $desktop 'Run PC Maintenance.lnk'

$shell = New-Object -ComObject WScript.Shell
$sc = $shell.CreateShortcut($lnkPath)
$sc.TargetPath       = $launcher
$sc.WorkingDirectory = $PSScriptRoot
$sc.WindowStyle      = 1                      # normal window, output visible
$sc.IconLocation     = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe,0"
$sc.Description      = 'Run the Windows performance maintenance now (requests administrator rights).'
$sc.Save()

Write-Output "Shortcut created: $lnkPath"
Write-Output "  Target : $($sc.TargetPath)"
Write-Output "  Starts in: $($sc.WorkingDirectory)"

# Registers (or repairs) the Daily-Performance-Tune scheduled task.
# Run elevated:  powershell -ExecutionPolicy Bypass -File .\register-task.ps1

$ErrorActionPreference = 'Stop'

$isAdmin = (New-Object Security.Principal.WindowsPrincipal(
    [Security.Principal.WindowsIdentity]::GetCurrent())
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Write-Host "Run this elevated." -ForegroundColor Red; exit 1 }

$scriptPath = Join-Path $PSScriptRoot 'daily-tune.ps1'
if (-not (Test-Path -LiteralPath $scriptPath)) {
    Write-Host "daily-tune.ps1 not found at $scriptPath" -ForegroundColor Red
    exit 1
}

$taskName = 'Daily-Performance-Tune'
$action = New-ScheduledTaskAction `
    -Execute 'powershell.exe' `
    -Argument ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f $scriptPath)

$trigger = New-ScheduledTaskTrigger -Daily -At '09:00'

$settings = New-ScheduledTaskSettingsSet `
    -StartWhenAvailable `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 20) `
    -MultipleInstances IgnoreNew

# Interactive + highest: the toast lands in this user's session and the task can
# still disable updater tasks that require administrator rights.
$principal = New-ScheduledTaskPrincipal `
    -UserId ("{0}\{1}" -f $env:USERDOMAIN, $env:USERNAME) `
    -LogonType Interactive `
    -RunLevel Highest

Register-ScheduledTask -TaskName $taskName `
    -Action $action -Trigger $trigger -Settings $settings -Principal $principal `
    -Description 'Daily performance tuning: power plan, search index exclusions, junk task disable.' `
    -Force | Out-Null

$t = Get-ScheduledTask -TaskName $taskName
$i = Get-ScheduledTaskInfo -TaskName $taskName
Write-Output ""
Write-Output "Task     : $($t.TaskName)  State=$($t.State)"
Write-Output "Runs as  : $($t.Principal.UserId)  RunLevel=$($t.Principal.RunLevel)  LogonType=$($t.Principal.LogonType)"
Write-Output "Command  : $($t.Actions[0].Execute) $($t.Actions[0].Arguments)"
Write-Output "Trigger  : daily at $($t.Triggers[0].StartBoundary)"
Write-Output "Next run : $($i.NextRunTime)"

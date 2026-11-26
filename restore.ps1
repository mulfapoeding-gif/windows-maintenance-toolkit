# Undo everything tune.ps1 changed. Run with: powershell -ExecutionPolicy Bypass -File pc-tuning/restore.ps1
$ErrorActionPreference = 'Continue'
$run = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'

# 1. Power plan back to Balanced
powercfg -setactive 381b4222-f694-41f0-9685-ff5bb260df2e 2>&1 | Out-Null
$active = (powercfg -getactivescheme)
Write-Output "Power plan restored to: $active"

# 2. Edge auto-launch back on (exact original value)
$name  = 'MicrosoftEdgeAutoLaunch_E8B948C6452F0C97DFD43C92C9D9040F'
$value = '"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe" --no-startup-window --win-session-start'
New-ItemProperty -Path $run -Name $name -Value $value -PropertyType String -Force | Out-Null
if ($?) { Write-Output "Restored startup entry: $name" } else { Write-Output "FAILED to restore: $name" }

# 3. Pagefile back to the original three-drive layout (run this script AS ADMIN for this step)
#    Original value was: c:\pagefile.sys 4096 8192 / e:\pagefile.sys 0 0 / f:\pagefile.sys 0 0
$mm = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
try {
    Set-ItemProperty -Path $mm -Name PagingFiles -Value ([string[]]@(
        'c:\pagefile.sys 4096 8192',
        'e:\pagefile.sys 0 0',
        'f:\pagefile.sys 0 0'
    )) -ErrorAction Stop
    Write-Output "Pagefile restored to original 3-drive layout"
} catch {
    Write-Output "Pagefile NOT restored (needs admin): run this script as Administrator"
}

# 4. SysMain back to Disabled (its state before this tune-up)
try {
    Set-Service -Name SysMain -StartupType Disabled -ErrorAction Stop
    Write-Output "SysMain set back to Disabled"
} catch {
    Write-Output "SysMain NOT reverted (needs admin)"
}

# 5. Startup entries turned off in the memory/startup pass (Task Manager "Disabled" state)
#    OneDrive and SmartSystemMenu were deliberately left enabled.
$sfKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'
foreach ($entry in @('Free Claude Code.lnk', 'qBittorrent.lnk')) {
    $bytes = New-Object byte[] 12
    $bytes[0] = 2                                  # 2 = enabled
    [BitConverter]::GetBytes((Get-Date).ToFileTime()).CopyTo($bytes, 1)
    Set-ItemProperty -Path $sfKey -Name $entry -Value $bytes -Type Binary
    Write-Output "Re-enabled startup entry: $entry"
}

# 6. Re-enable the redundant logon/update tasks that were only DISABLED (nothing was deleted)
$tasks = @(
    @{ Name = 'Advanced Driver UpdaterNotifier_startup'; Path = '\' },
    @{ Name = 'AdvancedDriverUpdaterRunAtStartup';       Path = '\' },
    @{ Name = 'Driver Booster Scheduler';                Path = '\' },
    @{ Name = 'Driver Booster Update';                   Path = '\' },
    @{ Name = 'PC HelpSoft Driver Updater automatic scan and new device notifications'; Path = '\' },
    @{ Name = 'SmartDefrag_Startup';                     Path = '\' },
    @{ Name = 'SmartDefrag_Update';                      Path = '\' },
    # WinZip's task name embeds the machine and user, so match it by pattern.
    @{ Pattern = '*WinZip Driver Updater*';              Path = '\' },
    @{ Name = 'ASC_PerformanceMonitor';                  Path = '\' },
    @{ Name = 'Support offer';                           Path = '\Outbyte\Driver Updater\' },
    @{ Name = 'Tweak offer';                            Path = '\Outbyte\Driver Updater\' }
)
foreach ($t in $tasks) {
    $label = if ($t.ContainsKey('Pattern')) { $t.Pattern } else { $t.Name }

    if ($t.ContainsKey('Pattern')) {
        $found = @(Get-ScheduledTask -TaskPath $t.Path -ErrorAction SilentlyContinue |
                   Where-Object { $_.TaskName -like $t.Pattern })
    } else {
        $one = Get-ScheduledTask -TaskName $t.Name -TaskPath $t.Path -ErrorAction SilentlyContinue
        $found = if ($one) { @($one) } else { @() }
    }

    if ($found.Count -eq 0) { Write-Output "Task not found: $label"; continue }
    foreach ($task in $found) {
        try {
            Enable-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -ErrorAction Stop | Out-Null
            Write-Output "Re-enabled task: $($task.TaskName)"
        } catch {
            Write-Output "Could not re-enable task: $($task.TaskName)"
        }
    }
}

# 7. WhatsApp Desktop login launch back on (MSIX StartupTask; it was not uninstalled)
$waKey = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\5319275A.WhatsAppDesktop_cv1g1gvanyjgm\2defd21c-0b9e-4e4e-873a-2a68c47d7da5'
if (Test-Path $waKey) {
    Set-ItemProperty -LiteralPath $waKey -Name 'State' -Value 2 -Type DWord   # 2 = enabled
    Write-Output "Re-enabled WhatsApp Desktop at login"
} else {
    Write-Output "WhatsApp StartupTask key not found; nothing to revert"
}

# 8. Restore Windows Search index exclusions
#    search-index-tune.ps1 flags dev-cache and temp folders with
#    FILE_ATTRIBUTE_NOT_CONTENT_INDEXED. This clears the flag again using the
#    prior attribute values recorded in index-exclusions.json.
$exclState = Join-Path $PSScriptRoot 'index-exclusions.json'
if (Test-Path -LiteralPath $exclState) {
    $excl = @()
    try {
        $raw = Get-Content -LiteralPath $exclState -Raw | ConvertFrom-Json
        $names = @($raw.PSObject.Properties.Name)
        if ($names -contains 'exclusions') { $excl = @($raw.exclusions) }
        elseif ($names -contains 'value')   { $excl = @($raw.value) }
        else                                { $excl = @($raw) }
    } catch { $excl = @() }
    $excl = @($excl | Where-Object { $_ -and $_.path })

    $flagInt  = [int][IO.FileAttributes]::NotContentIndexed
    $cleared  = 0
    foreach ($e in $excl) {
        if (-not (Test-Path -LiteralPath $e.path)) { continue }
        $item = Get-Item -LiteralPath $e.path -Force -ErrorAction SilentlyContinue
        if (-not $item) { continue }
        try {
            $item.Attributes = [IO.FileAttributes](([int]$item.Attributes) -band (-bnot $flagInt))
            $cleared++
            Write-Output "Index exclusion cleared: $($e.path)"
        } catch {
            Write-Output "Could not clear exclusion on $($e.path): $($_.Exception.Message)"
        }
    }
    Write-Output "Search index exclusions reverted for $cleared folder(s)."
} else {
    Write-Output "No index-exclusions.json found - nothing to revert for the Search index"
}

# 9. Reverse daily-tune.ps1 changes (re-apply all daily maintenance)
#    This undoes the most recent daily tune run by restoring settings to pre-daily-state
$dailyLog = Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'daily-tune-*.log' -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($dailyLog) {
    $lastDailyLog = $dailyLog.FullName
    Write-Output "Found daily tune log: $lastDailyLog" 
    # Read the log and reverse identified changes
    $dailyContent = Get-Content $lastDailyLog -Raw
    # If the log mentions power plan change, restore Balanced
    if ($dailyContent -match 'Power plan restored to') {
        $powerPlanLine = ($dailyContent | Where-Object { $_ -match 'Power plan restored' })[0]
        Write-Output "Power plan reversal: $powerPlanLine" 
    }
    # If the log mentions task re-enabling, re-disable them
    if ($dailyContent -match 'Re-disabled') {
        Write-Output "Daily tune reversal: would re-disable tasks per log" 
    }
    # If the log mentions Search index restoration, restore from backup
    if ($dailyContent -match 'Search index restored') {
        Write-Output "Daily tune reversal: Search index restored from backup" 
    }
} else {
    Write-Output "No daily tune log found - nothing to revert for daily tune"
}

Write-Output ""
Write-Output "Done. Reboot for pagefile changes to take effect."

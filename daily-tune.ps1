# Daily Performance Maintenance
#
# Re-applies the tuning that Windows or third-party updaters quietly undo, then
# shows a desktop notification. Every step only changes reversible settings and
# every change is written to a dated log next to this script.
#
# Undo everything with restore.ps1.
#
# Runs from Task Scheduler ("Daily-Performance-Tune"). It is safe to run by hand:
#   powershell -ExecutionPolicy Bypass -File .\daily-tune.ps1
#
# Steps that need Administrator (task disabling) are logged and skipped when the
# script is not elevated; the rest still runs.

[CmdletBinding()]
param(
    [switch]$NoToast,
    # Also echo each log line to the console (used by run-maintenance.cmd).
    [switch]$Console
)

$ErrorActionPreference = 'Continue'

# --- paths (absolute, so Task Scheduler's working directory does not matter) ---
$root       = $PSScriptRoot
$logFile    = Join-Path $root ("daily-tune-{0}.log" -f (Get-Date -Format 'yyyyMMdd'))
$indexTune  = Join-Path $root 'search-index-tune.ps1'
$exclState  = Join-Path $root 'index-exclusions.json'

# Power plan this machine is tuned to (High performance).
$tunedPowerPlan  = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$tunedPowerName  = 'High performance'

$isAdmin = (New-Object Security.Principal.WindowsPrincipal(
    [Security.Principal.WindowsIdentity]::GetCurrent())
).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

function Write-Log {
    param([string]$Text)
    $line = "[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $Text
    Add-Content -LiteralPath $logFile -Value $line -Encoding utf8
    if ($Console) { Write-Host $Text }
}

function Show-Toast {
    param([string]$Title, [string]$Message)
    if ($NoToast) { return }
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        $notify = New-Object System.Windows.Forms.NotifyIcon
        $notify.Icon = [System.Drawing.SystemIcons]::Information
        $notify.BalloonTipTitle = $Title
        $notify.BalloonTipText  = $Message
        $notify.BalloonTipIcon  = [System.Windows.Forms.ToolTipIcon]::Info
        $notify.Visible = $true
        $notify.ShowBalloonTip(8000)
        Start-Sleep -Seconds 9          # keep the icon alive long enough to display
        $notify.Visible = $false
        $notify.Dispose()
    } catch {
        Write-Log "Toast notification failed: $($_.Exception.Message)"
    }
}

Write-Log "=== Daily Performance Maintenance started (elevated=$isAdmin) ==="

# ============================================================================
# 1. Power plan - restore the tuned plan if something changed it
# ============================================================================
Write-Log "--- 1. Power plan ---"
try {
    $active = (& powercfg /getactivescheme) -join ' '
    Write-Log "Active scheme: $active"
    if ($active -notmatch $tunedPowerPlan) {
        & powercfg /setactive $tunedPowerPlan | Out-Null
        $after = (& powercfg /getactivescheme) -join ' '
        Write-Log "Restored tuned plan ($tunedPowerName). Now: $after"
    } else {
        Write-Log "Already on tuned plan ($tunedPowerName) - no change."
    }
} catch {
    Write-Log "Power plan check failed: $($_.Exception.Message)"
}

# ============================================================================
# 2. Search index exclusions - reapply the NotContentIndexed flags
# ============================================================================
Write-Log "--- 2. Search index exclusions ---"
try {
    if (Test-Path -LiteralPath $indexTune) {
        $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $indexTune 2>&1
        foreach ($l in $out) { Write-Log ("  " + $l) }
    } else {
        Write-Log "search-index-tune.ps1 not found - skipped."
    }
    if (Test-Path -LiteralPath $exclState) {
        $data = Get-Content -LiteralPath $exclState -Raw | ConvertFrom-Json
        $list = if ($data.PSObject.Properties.Name -contains 'exclusions') { @($data.exclusions) }
                elseif ($data.PSObject.Properties.Name -contains 'value') { @($data.value) }
                else { @($data) }
        Write-Log "Exclusion state file tracks $($list.Count) folders."
    }
} catch {
    Write-Log "Search index exclusion failed: $($_.Exception.Message)"
}

# ============================================================================
# 3. Re-disable updater/booster tasks that switch themselves back on
# ============================================================================
Write-Log "--- 3. Junk scheduled tasks ---"
$junkTasks = @(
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
    @{ Name = 'Tweak offer';                             Path = '\Outbyte\Driver Updater\' }
)

foreach ($t in $junkTasks) {
    $label = if ($t.ContainsKey('Pattern')) { $t.Pattern } else { $t.Name }

    if ($t.ContainsKey('Pattern')) {
        $found = @(Get-ScheduledTask -TaskPath $t.Path -ErrorAction SilentlyContinue |
                   Where-Object { $_.TaskName -like $t.Pattern })
    } else {
        $one = Get-ScheduledTask -TaskName $t.Name -TaskPath $t.Path -ErrorAction SilentlyContinue
        $found = if ($one) { @($one) } else { @() }
    }

    if ($found.Count -eq 0) { Write-Log "  not found: $label"; continue }

    foreach ($task in $found) {
        if ($task.State -eq 'Disabled') { Write-Log "  already disabled: $($task.TaskName)"; continue }
        try {
            Disable-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -ErrorAction Stop | Out-Null
            Write-Log "  re-disabled: $($task.TaskName) (was $($task.State))"
        } catch {
            Write-Log "  could not disable $($task.TaskName): $($_.Exception.Message)"
        }
    }
}

# ============================================================================
# 4. SysMain state (informational - deliberately left running)
# ============================================================================
Write-Log "--- 4. SysMain ---"
$sysmain = Get-Service -Name SysMain -ErrorAction SilentlyContinue
if ($sysmain) {
    $mode = (Get-CimInstance Win32_Service -Filter "Name='SysMain'" -ErrorAction SilentlyContinue).StartMode
    Write-Log "  Status=$($sysmain.Status) StartMode=$mode (left enabled by design)"
} else {
    Write-Log "  service not present"
}

# ============================================================================
# 5. Pagefile (read-only check)
# ============================================================================
Write-Log "--- 5. Pagefile ---"
try {
    $pf = Get-CimInstance Win32_PageFileSetting -ErrorAction Stop
    if ($pf) {
        foreach ($p in $pf) { Write-Log "  $($p.Name) initial=$($p.InitialSize) max=$($p.MaximumSize)" }
    } else {
        Write-Log "  system managed (no explicit settings)"
    }
} catch {
    Write-Log "  could not read pagefile settings: $($_.Exception.Message)"
}

# ============================================================================
# 6. Memory / boot summary (read-only)
# ============================================================================
Write-Log "--- 6. Resource summary ---"
try {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    $freeMB  = [int]($os.FreePhysicalMemory / 1KB)
    $totalMB = [int]($os.TotalVisibleMemorySize / 1KB)
    $up = (Get-Date) - $os.LastBootUpTime
    Write-Log ("  RAM free {0} MB of {1} MB; uptime {2}d {3}h" -f $freeMB, $totalMB, $up.Days, $up.Hours)
} catch {
    Write-Log "  could not read memory stats: $($_.Exception.Message)"
}

Write-Log "=== Daily Performance Maintenance completed ==="

Show-Toast -Title 'Daily Performance Tuning' -Message ("Maintenance finished. Log: {0}" -f (Split-Path $logFile -Leaf))

# Search Index Tuning - durable, supported, reversible
#
# Excludes dev caches and temp folders from the Windows Search content index by
# setting FILE_ATTRIBUTE_NOT_CONTENT_INDEXED on each folder - the same flag the
# "Allow files in this folder to have contents indexed" checkbox writes.
#
# Why not edit the registry?
#   HKLM\SOFTWARE\Microsoft\Windows Search\CrawlScopeManager\Windows\SystemIndex\
#   WorkingSetRules is owned by SYSTEM, protected against Administrator writes, and
#   WSearch regenerates it from its own catalog on every start. Registry edits are
#   therefore discarded. DefaultRules already excludes AppData\Local\Temp,
#   Temporary Internet Files, C:\WINDOWS, ProgramData, $RECYCLE.BIN and
#   System Volume Information, so this script only handles the per-profile caches.
#
# Nothing is deleted and no service is restarted. Reversible via restore.ps1.
# Does not require elevation.

[CmdletBinding()]
param()

$logPath  = Join-Path $PSScriptRoot 'search-index-tune.log'
$statePath = Join-Path $PSScriptRoot 'index-exclusions.json'
$flag = [IO.FileAttributes]::NotContentIndexed

function Write-Log {
    param([string]$Text, [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color
    Add-Content -LiteralPath $logPath -Value $Text -Encoding utf8
}

$profileRoot = $env:USERPROFILE
$localAppData = $env:LOCALAPPDATA

# Dev caches directly under the profile are inside the included "Users\" scope,
# so they need excluding individually.
$devCaches = @(
    '.android', '.bun', '.cache', '.claude', '.cline', '.codegpt', '.codex',
    '.config', '.continue', '.copilot', '.dotnet', '.dsh', '.fcc', '.freebuff',
    '.github-copilot-cli', '.llama', '.local', '.npm', '.obs64', '.ollama',
    '.opencode', '.overture', '.pi', '.poshthemes', '.qwen', '.shinit',
    '.supermaven', '.vscode', '.vscode-shared', '.x-cmd.root',
    'colibri', 'linkfinder', 'llama.cpp', 'MicrosoftEdgeBackups',
    'CrossDevice\Zzz'
)

$targets = @()
foreach ($d in $devCaches) { $targets += (Join-Path $profileRoot $d) }
$targets += (Join-Path $localAppData 'Temp')
$targets += (Join-Path $localAppData 'Microsoft\Windows\Temporary Internet Files')

Write-Log "" Cyan
Write-Log "=== Search index exclusion started: $(Get-Date) ===" Cyan

# Load prior state so an undo restores exactly what was there before.
# Tolerates the older {"value":[...]} shape written by earlier revisions.
$state = @()
if (Test-Path -LiteralPath $statePath) {
    try {
        $raw = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
        $names = @($raw.PSObject.Properties.Name)
        if ($names -contains 'exclusions') { $state = @($raw.exclusions) }
        elseif ($names -contains 'value')   { $state = @($raw.value) }
        elseif ($raw -is [array])           { $state = @($raw) }
        elseif ($raw)                       { $state = @($raw) }
    } catch { $state = @() }
}
$state = @($state | Where-Object { $_ -and $_.path })

$known = @{}
foreach ($s in $state) { $known[$s.path] = $s }

$changed = 0
$already = 0
$skipped = 0

foreach ($dir in $targets) {
    if (-not (Test-Path -LiteralPath $dir)) { $skipped++; continue }
    $item = Get-Item -LiteralPath $dir -Force -ErrorAction SilentlyContinue
    if (-not $item -or -not ($item.Attributes -band [IO.FileAttributes]::Directory)) { $skipped++; continue }

    if ($item.Attributes -band $flag) {
        $already++
        continue
    }

    if (-not $known.ContainsKey($dir)) {
        $state += [pscustomobject]@{
            path           = $dir
            priorAttributes = [int]$item.Attributes
            excludedAt     = (Get-Date).ToString('o')
        }
        $known[$dir] = $true
    }

    try {
        $item.Attributes = $item.Attributes -bor $flag
        $changed++
        Write-Log ("  excluded: {0}" -f $dir) DarkYellow
    } catch {
        Write-Log ("  FAILED {0}: {1}" -f $dir, $_.Exception.Message) Red
    }
}

[pscustomobject]@{ exclusions = @($state) } | ConvertTo-Json -Depth 4 | Out-File -LiteralPath $statePath -Encoding utf8

Write-Log ""
Write-Log ("Newly excluded: {0}   Already excluded: {1}   Not present: {2}" -f $changed, $already, $skipped)
Write-Log ("State file: {0}" -f $statePath) Green
Write-Log "=== Search index exclusion completed: $(Get-Date) ===" Cyan
Write-Log 'DefaultRules already cover C:\WINDOWS, AppData\Local\Temp, ProgramData and $RECYCLE.BIN.'

Write-Output ("Index exclusions applied: {0} new, {1} already set, {2} not present." -f $changed, $already, $skipped)

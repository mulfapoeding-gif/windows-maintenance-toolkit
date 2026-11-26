$subPath = 'SOFTWARE\Microsoft\Windows Search\CrawlScopeManager\Windows\SystemIndex\WorkingSetRules'
$lm = [Microsoft.Win32.Registry]::LocalMachine
$sk = $lm.OpenSubKey($subPath, [Microsoft.Win32.RegistryKeyPermissionCheck]::ReadSubTree,
    [System.Security.AccessControl.RegistryRights]::ReadPermissions)
$sd = $sk.GetAccessControl()
Write-Output ("WorkingSetRules owner : " + $sd.GetOwner([System.Security.Principal.NTAccount]).Value)
Write-Output ("WorkingSetRules rules : " + $sk.SubKeyCount)
$sk.Close()

$task = Get-ScheduledTask -TaskName 'Daily-Performance-Tune' -ErrorAction SilentlyContinue
if ($task) {
    Write-Output ("Task state            : " + $task.State)
    Write-Output ("Task script           : " + $task.Actions[0].Arguments)
    Write-Output ("Task principal        : " + $task.Principal.UserId + " / " + $task.Principal.RunLevel)
} else { Write-Output "Task missing" }

# sample of index exclusions
$flag = [int][IO.FileAttributes]::NotContentIndexed
$sample = (Join-Path $env:USERPROFILE '.bun'),
          (Join-Path $env:USERPROFILE '.vscode'),
          (Join-Path $env:LOCALAPPDATA 'Temp')
foreach ($p in $sample) {
    if (Test-Path -LiteralPath $p) {
        $it = Get-Item -LiteralPath $p -Force
        Write-Output ("excluded {0,-55} {1}" -f $p, [bool](([int]$it.Attributes) -band $flag))
    }
}

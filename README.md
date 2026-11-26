# Windows Maintenance Toolkit

A small, reversible **daily maintenance job** for Windows 10/11 that re-applies the handful of settings
Windows and third-party "updater" tools quietly undo — then tells you what it did.

The point is not a one-shot tweak list. Most optimisation guides tell you to flip settings once; a driver
booster, an update, or a reboot quietly flips them back. This runs every morning, re-applies what drifted,
writes a log, and can be reversed at any time.

Nothing is uninstalled, no files are deleted, and no service is disabled.

---

## What it does

| # | Step | Behaviour |
|---|------|-----------|
| 1 | **Power plan** | Restores the *High performance* plan if something switched it back to Balanced |
| 2 | **Search index** | Flags dev-cache and temp folders `NOT_CONTENT_INDEXED` so the indexer stops crawling them |
| 3 | **Junk scheduled tasks** | Re-disables updater/booster/offer tasks that turn themselves back on |
| 4 | **SysMain** | Reports state only — deliberately **left running** |
| 5 | **Pagefile** | Reports configuration only |
| 6 | **Resource summary** | Free RAM, uptime |

Then it raises a toast notification and appends to `daily-tune-YYYYMMDD.log`.

## What it deliberately does *not* do

- No service disabling, no "debloat", no telemetry hacks, no AppX removal
- No registry scavenging or cleanup
- No file deletion anywhere
- No third-party installs

Every change it makes is a reversible setting, recorded so `restore.ps1` can undo it.

---

## Requirements

- Windows 10 or 11
- Windows PowerShell 5.1 (built in — no install needed)
- Administrator rights **only** for step 3 (disabling scheduled tasks). Everything else runs unelevated, and
  the elevated-only step is skipped with a log entry when not running as admin.

## Install

1. Copy this folder somewhere permanent, e.g. `C:\Tools\windows-maintenance`
2. Register the daily task (run in an **elevated** shell):
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\register-task.ps1
   ```
   This creates `Daily-Performance-Tune`, daily at 09:00, running as your user with highest privileges.
3. Optional — a desktop shortcut for manual runs:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\create-shortcut.ps1
   ```

## Run it manually

Double-click **Run PC Maintenance** (the shortcut) or `run-maintenance.cmd`. It asks for elevation, streams
the log live, then leaves the window open.

Or from a terminal:
```powershell
powershell -ExecutionPolicy Bypass -File .\daily-tune.ps1 -Console
```

## Undo everything

```powershell
powershell -ExecutionPolicy Bypass -File .\restore.ps1
```

This re-enables the disabled tasks, clears the search-index flags recorded in `index-exclusions.json`,
restores the startup entries, and reverts the power plan. Reboot afterwards if the pagefile was changed.

---

## Files

| File | Purpose |
|------|---------|
| `daily-tune.ps1` | The maintenance job itself. Run by the task, or by hand with `-Console` |
| `search-index-tune.ps1` | Applies the index exclusions; run standalone, also called by `daily-tune.ps1` |
| `restore.ps1` | Undoes everything, step by step |
| `register-task.ps1` | Creates/repairs the `Daily-Performance-Tune` scheduled task |
| `run-maintenance.cmd` | Double-click launcher; self-elevates, keeps output on screen |
| `create-shortcut.ps1` | Puts a "Run PC Maintenance" shortcut on your Desktop |
| `verify.ps1` | Shows current task config, index flags and registry key state |
| `index-exclusions.json` | Written at runtime — the undo record for the index flags |

`*.log`, `index-exclusions.json` and any `search-index-backup-*.json` are local runtime state and are
git-ignored: they contain machine paths, not code.

---

## Why the search index uses file attributes, not the registry

The obvious approach — deleting rules from
`HKLM\SOFTWARE\Microsoft\Windows Search\CrawlScopeManager\Windows\SystemIndex\WorkingSetRules` — does not
work, and it is worth knowing why:

- The key is owned by `NT AUTHORITY\SYSTEM`. `NT SERVICE\WSearch` has full control; **Administrators only
  hold inherit-only ACEs**, so even an elevated process gets *"Requested registry access is not allowed"*
  unless it first takes ownership of each rule subkey.
- Even when ownership is taken and rules are deleted successfully, **`WSearch` regenerates the working set
  from its own catalog on the next service start**. The deletions disappear.

What does work is `FILE_ATTRIBUTE_NOT_CONTENT_INDEXED` — the same flag the *"Allow files in this folder to
have their contents indexed"* checkbox writes. It needs no admin, survives service restarts, and is
trivially reversible.

Windows' own `DefaultRules` already exclude `C:\Windows`, `AppData\Local\Temp`, `Temporary Internet Files`,
`ProgramData`, `$RECYCLE.BIN`, `System Volume Information` and `Windows.*`. So this only needs to handle
per-profile dev caches, and it leaves `Users\` in scope so Start-menu and Documents search keep working.

---

## Caveats

- **The High performance power plan is enforced daily.** If you want Balanced (battery), edit
  `$tunedPowerPlan` in `daily-tune.ps1` or delete section 1 — otherwise your choice is reverted each morning.
- **Some apps fight back.** Smart Defrag re-enables its own startup task when the app runs, so the log shows
  `re-disabled: SmartDefrag_Startup` most days. That is expected; to stop the churn, turn off its autostart
  inside the app.
- **Two folders may lack an undo record.** Folders already flagged before the state file existed are excluded
  but not tracked in `index-exclusions.json`, so `restore.ps1` will not clear those specific flags. Clear them
  manually via folder Properties → Advanced → *Allow files in this folder to have contents indexed*.
- **Search quality is not measured.** The job stops the indexer crawling caches; it does not verify search
  results afterwards. Expect the index to re-settle over a day or two.
- Developed and tested on Windows 11. Windows 10 should work (same cmdlets and attributes) but is untested.
- Use at your own risk. Read the scripts before running them — that advice applies to everything you download,
  including this.

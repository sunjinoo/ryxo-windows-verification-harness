<#
  Does the desktop background actually change, and does the buyer's own background come back?

  The readings are the point, so every step prints what reg.exe printed rather than a summary of it:
    1. the baseline in HKCU\Control Panel\Desktop and whether the backup file exists
    2. Ryxo.cmd --apply-theme=<key>, through the launcher, as a buyer would run it
    3. the registry again - the decisive reading
    4. a desktop screenshot with the runner's own console out of the way
    5. Ryxo.cmd --restore-wallpaper, then the registry again and the backup file again
    6. a plain start with the switch on and no UI at all, registry read while it runs
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,
  [Parameter(Mandatory = $true)][string]$OutDir,
  [string]$ThemeKey = '07',
  [int]$SettleSeconds = 12
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$env:JAVA_TOOL_OPTIONS = '-Dprism.order=sw'
. (Join-Path $PSScriptRoot 'diag-lib.ps1')
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

Add-Type -ErrorAction SilentlyContinue -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class WP {
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
}
"@

$R = [ordered]@{ root = $Root; theme_key = $ThemeKey }
$heart = Join-Path $OutDir 'heartbeat.txt'
function Beat([string]$m) { Say $m; Add-Content -Path $heart -Value ("[{0}] {1}" -f (Now), $m) }

$appLog = Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'
$launcherLog = Join-Path $env:APPDATA 'Ryxo\logs\launcher.log'
function AppLines { if (Test-Path $appLog) { @(Get-Content $appLog) } else { @() } }
function Clear-AppLog { Remove-Item $appLog -Force -ErrorAction SilentlyContinue }
function Save-AppLog([string]$tag) {
  if (Test-Path $appLog) { Copy-Item $appLog (Join-Path $OutDir ("ryxo-{0}.log.txt" -f $tag)) -Force -ErrorAction SilentlyContinue }
  if (Test-Path $launcherLog) { Copy-Item $launcherLog (Join-Path $OutDir ("launcher-{0}.log.txt" -f $tag)) -Force -ErrorAction SilentlyContinue }
}
function Wall-Lines { @(AppLines | Where-Object { $_ -match 'wallpaper|Wallpaper|SystemParametersInfo|SPI_|desktop background|theme' }) }

function Reg-Desktop([string]$label) {
  Beat "  $label"
  $all = @()
  foreach ($v in @('WallPaper', 'WallpaperStyle', 'TileWallpaper')) {
    $r = & reg.exe query 'HKCU\Control Panel\Desktop' /v $v 2>&1
    foreach ($line in $r) { $all += $line.ToString(); Beat ('    ' + $line.ToString()) }
  }
  return $all
}
function Backup-State([string]$label) {
  $b = Join-Path $env:APPDATA 'Ryxo\wallpaper-backup.txt'
  $exists = Test-Path $b
  Beat "  $label backup file $(if ($exists) { 'EXISTS' } else { 'does not exist' }): $b"
  $c = @()
  if ($exists) { $c = @(Get-Content $b); $c | ForEach-Object { Beat ('    ' + $_) } }
  return [pscustomobject]@{ exists = $exists; contents = $c }
}

function Get-WallpaperPath {
  $v = (Get-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -ErrorAction SilentlyContinue).WallPaper
  return [string]$v
}
function Save-Desktop([string]$name) {
  $console = [IntPtr]::Zero
  foreach ($w in [DW]::Top()) {
    $f = $w.Split('|')
    if ($f[2] -eq 'CASCADIA_HOSTING_WINDOW_CLASS') { $console = [IntPtr]([Convert]::ToInt64($f[0], 16)); break }
  }
  if ($console -ne [IntPtr]::Zero) { [WP]::ShowWindow($console, 6) | Out-Null; Start-Sleep -Seconds 2 }
  $shot = Save-Screen $OutDir $name
  if ($console -ne [IntPtr]::Zero) { [WP]::ShowWindow($console, 9) | Out-Null; Start-Sleep -Seconds 1 }
  return $shot
}

# closeToTray has to be off, or a close hides the app to the tray and nothing is restored on exit.
$settingsDir = Join-Path $env:APPDATA 'Ryxo'
New-Item -ItemType Directory -Force -Path $settingsDir | Out-Null
$settingsFile = Join-Path $settingsDir 'settings-lite.json'
$R.settings_file = $settingsFile
if (Test-Path $settingsFile) {
  $R.settings_before = @(Get-Content $settingsFile)
  Beat "  settings before this script touched them [$settingsFile], verbatim:"
  $R.settings_before | ForEach-Object { Beat ('    ' + $_) }
} else {
  Beat "  no settings file yet at [$settingsFile]"
}
# Merge, never replace: a settings file carrying only closeToTray would switch the desktop layer off by omission and
# then a skipped wallpaper call would look like a missing one.
$cfg = $null
if (Test-Path $settingsFile) { try { $cfg = Get-Content $settingsFile -Raw | ConvertFrom-Json } catch { $cfg = $null } }
if (-not $cfg) { $cfg = New-Object psobject }
if (-not ($cfg.PSObject.Properties.Name -contains 'ui')) { $cfg | Add-Member -NotePropertyName ui -NotePropertyValue (New-Object psobject) -Force }
$cfg.ui | Add-Member -NotePropertyName closeToTray -NotePropertyValue $false -Force
$cfg | ConvertTo-Json -Depth 10 | Set-Content -Path $settingsFile -Encoding UTF8
$R.settings_after = @(Get-Content $settingsFile)
Beat "  settings now [$settingsFile], verbatim:"
$R.settings_after | ForEach-Object { Beat ('    ' + $_) }"

$cmd = Join-Path $Root 'Ryxo.cmd'
$java = Join-Path $Root 'runtime\bin\java.exe'
$R.launcher_present = Test-Path $cmd
$R.jar_entry_present = Test-Path $java

# ---------- 1: the baseline ----------
Beat '1: baseline'
$preBackup = Join-Path $env:APPDATA 'Ryxo\wallpaper-backup.txt'
# Nothing is deleted by hand here. The backup is recorded exactly as found, and then the precondition for the healing
# check is planted: the build before this one could leave a backup that records a path inside our own wallpapers
# folder, which made the restore put the app's own picture back instead of the buyer's. Plant that, the way the old
# build left it, so this round can show the app clears it.
$R.backup_at_start = Backup-State 'at the start of this round, before anything of ours runs'
$badBackup = Join-Path $env:APPDATA 'Ryxo\wallpapers\07.jpg'
New-Item -ItemType Directory -Force -Path (Split-Path $preBackup) | Out-Null
Set-Content -LiteralPath $preBackup -Value $badBackup -Encoding ASCII
$R.backup_planted = Backup-State 'planted by the harness as the precondition: a backup recording a path inside our own wallpapers folder'
$R.reg_baseline = Reg-Desktop 'HKCU\Control Panel\Desktop, before anything of ours runs'
$R.baseline_path = Get-WallpaperPath
$R.backup_baseline = Backup-State 'baseline'

# ---------- 2: apply a theme through the launcher ----------
Beat "2: Ryxo.cmd --apply-theme=$ThemeKey through the launcher, as a buyer runs it"
Clear-AppLog
$lp = Start-Process -FilePath $cmd -ArgumentList @("--apply-theme=$ThemeKey") -WorkingDirectory $Root -PassThru
$null = $lp.WaitForExit(15000)
Beat "  Ryxo.cmd itself returned: exited=$($lp.HasExited) exitcode=$(if ($lp.HasExited) { $lp.ExitCode } else { 'still running' })"
Start-Sleep -Seconds $SettleSeconds
$R.app_running_after_apply = @(Get-Process -Name javaw, java -ErrorAction SilentlyContinue | ForEach-Object { "$($_.ProcessName)#$($_.Id)" })
Beat "  runtimes still running after the apply: $($R.app_running_after_apply -join ', ')"
$R.apply_app_lines = Wall-Lines
Beat '  the app''s own lines mentioning the wallpaper, verbatim:'
$R.apply_app_lines | ForEach-Object { Beat ('    ' + $_) }
Save-AppLog 'apply'

# ---------- 2b: the same request with the exit code visible ----------
# Ryxo.cmd starts the app through wscript and returns at once, so the launcher cannot report the app's own exit code.
# The same tokens are run straight against the runtime here only to read that number; the launcher path above is the
# one a buyer takes.
Beat '2b: the same argument straight to the runtime, for the exit code the launcher cannot pass back'
$jp = Start-Process -FilePath $java -ArgumentList @('-Dfile.encoding=UTF-8', '-cp', 'lib\*', 'com.dsx.ui.Main', "--apply-theme=$ThemeKey") -WorkingDirectory $Root -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $OutDir 'direct-apply-stdout.txt') -RedirectStandardError (Join-Path $OutDir 'direct-apply-stderr.txt')
$done = $jp.WaitForExit(60000)
Start-Sleep -Seconds 1
$R.direct_apply_exited = $done
$R.direct_apply_exit = $jp.ExitCode
$R.direct_apply_stdout = @(Get-Content (Join-Path $OutDir 'direct-apply-stdout.txt') -ErrorAction SilentlyContinue)
$R.direct_apply_stderr = @(Get-Content (Join-Path $OutDir 'direct-apply-stderr.txt') -ErrorAction SilentlyContinue)
Beat "  direct runtime exit: $($R.direct_apply_exit) (exited on its own: $done)"
Beat "  stdout [$($R.direct_apply_stdout -join ' | ')]"
Beat "  stderr [$($R.direct_apply_stderr -join ' | ')]"
$R.direct_apply_app_lines = Wall-Lines
Beat '  the app''s own lines from that run, verbatim:'
$R.direct_apply_app_lines | ForEach-Object { Beat ('    ' + $_) }
Save-AppLog 'direct-apply'
Get-Process -Name javaw, java -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2

# ---------- 3: the decisive reading ----------
Beat '3: the registry again, after the apply'
$R.reg_after_apply = Reg-Desktop 'HKCU\Control Panel\Desktop, after the apply'
$R.after_apply_path = Get-WallpaperPath
$R.wallpaper_moved = ($R.after_apply_path -ne $R.baseline_path)
$R.wallpaper_points_at_app = ($R.after_apply_path -match [regex]::Escape($env:APPDATA)) -or ($R.after_apply_path -match 'Ryxo')
Beat "  the wallpaper path moved: $($R.wallpaper_moved); it points at the app's own folders: $($R.wallpaper_points_at_app)"
$R.backup_after_apply = Backup-State 'after the apply'
$R.backup_healed = ($R.backup_after_apply.exists -and (($R.backup_after_apply.contents -join ' ') -match 'img0') -and -not (($R.backup_after_apply.contents -join ' ') -match 'wallpapers'))
Beat "  the backup now records the buyer's own picture and no longer a path inside our wallpapers folder: $($R.backup_healed)"

# ---------- 3b: the same apply a second time ----------
# This is the sequence that corrupted the buyer's backup on d49d828: apply, apply again, restore. The backup has to
# keep recording the buyer's own picture through the second apply, not the app's picture.
Beat "3b: Ryxo.cmd --apply-theme=$ThemeKey a second time"
Clear-AppLog
$ap2 = Start-Process -FilePath $cmd -ArgumentList @("--apply-theme=$ThemeKey") -WorkingDirectory $Root -PassThru
$null = $ap2.WaitForExit(15000)
Start-Sleep -Seconds $SettleSeconds
$R.second_apply_app_lines = Wall-Lines
Beat '  the app''s own lines, verbatim:'
$R.second_apply_app_lines | ForEach-Object { Beat ('    ' + $_) }
Save-AppLog 'second-apply'
$R.reg_after_second_apply = Reg-Desktop 'HKCU\Control Panel\Desktop, after the second apply'
$R.after_second_apply_path = Get-WallpaperPath
$R.backup_after_second_apply = Backup-State 'after the second apply'
$R.backup_still_original = ($R.backup_after_second_apply.exists -and (($R.backup_after_second_apply.contents -join ' ') -match 'img0'))
Beat "  the backup still records the buyer's own picture: $($R.backup_still_original)"

# ---------- 4: the desktop as it looks ----------
Beat '4: the desktop, runner console out of the way'
$R.desktop_after_apply = Save-Desktop 'desktop-after-apply.png'

# ---------- 5: hand the buyer's own background back ----------
Beat '5: Ryxo.cmd --restore-wallpaper'
Clear-AppLog
$rp = Start-Process -FilePath $cmd -ArgumentList @('--restore-wallpaper') -WorkingDirectory $Root -PassThru
$null = $rp.WaitForExit(15000)
Beat "  Ryxo.cmd itself returned: exited=$($rp.HasExited) exitcode=$(if ($rp.HasExited) { $rp.ExitCode } else { 'still running' })"
Start-Sleep -Seconds $SettleSeconds
$R.restore_app_lines = Wall-Lines
Beat '  the app''s own lines, verbatim:'
$R.restore_app_lines | ForEach-Object { Beat ('    ' + $_) }
Save-AppLog 'restore'
$rr = Start-Process -FilePath $java -ArgumentList @('-Dfile.encoding=UTF-8', '-cp', 'lib\*', 'com.dsx.ui.Main', '--restore-wallpaper') -WorkingDirectory $Root -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $OutDir 'direct-restore-stdout.txt') -RedirectStandardError (Join-Path $OutDir 'direct-restore-stderr.txt')
$null = $rr.WaitForExit(60000)
Start-Sleep -Seconds 1
$R.direct_restore_exit = $rr.ExitCode
Beat "  direct runtime exit for the restore: $($R.direct_restore_exit)"
Get-Process -Name javaw, java -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
$R.reg_after_restore = Reg-Desktop 'HKCU\Control Panel\Desktop, after the restore'
$R.after_restore_path = Get-WallpaperPath
$R.restored_to_original = ($R.after_restore_path -eq $R.baseline_path)
Beat "  back to the buyer's own path: $($R.restored_to_original)"
$R.backup_after_restore = Backup-State 'after the restore'
$R.desktop_after_restore = Save-Desktop 'desktop-after-restore.png'

# ---------- 6: a plain start, no UI at all ----------
Beat '6: a plain start with the switch on and nothing else, registry read while it runs'
Beat "  the settings the app will read, verbatim [$settingsFile]:"
@(Get-Content $settingsFile) | ForEach-Object { Beat ('    ' + $_) }
Clear-AppLog
$sp = Start-Process -FilePath $cmd -WorkingDirectory $Root -PassThru
$null = $sp.WaitForExit(15000)
Start-Sleep -Seconds 25
$R.start_wallpaper_lines = Wall-Lines
Beat '  the app''s own lines, verbatim:'
$R.start_wallpaper_lines | ForEach-Object { Beat ('    ' + $_) }
$R.reg_during_plain_start = Reg-Desktop 'HKCU\Control Panel\Desktop, while a plain start is running'
$R.during_start_path = Get-WallpaperPath
$R.set_at_start = ($R.during_start_path -ne $R.baseline_path)
Beat "  the wallpaper is set by a plain start with no UI: $($R.set_at_start)"
$R.desktop_during_plain_start = Save-Desktop 'desktop-plain-start.png'
Save-AppLog 'plain-start'

# ---------- the close, and what the buyer gets back ----------
Beat '7: close the app and read the registry again'
$hwnd = [IntPtr]::Zero
foreach ($w in [DW]::Top()) { $f = $w.Split('|'); if ($f[1] -cmatch '^Ryxo - ') { $hwnd = [IntPtr]([Convert]::ToInt64($f[0], 16)); Beat "  main window: $w"; break } }
$asked = $false
if ($hwnd -ne [IntPtr]::Zero) { $asked = [WP]::PostMessage($hwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) }
Beat "  asked the main window to close (WM_CLOSE): $asked"
$t1 = Get-Date
$alive = $true
while (((Get-Date) - $t1).TotalSeconds -lt 25) { $alive = [bool](Get-Process -Name javaw, java -ErrorAction SilentlyContinue); if (-not $alive) { break }; Start-Sleep -Seconds 1 }
$R.closed_cleanly = (-not $alive)
Beat "  the app exited on its own after the close: $($R.closed_cleanly)"
Start-Sleep -Seconds 3
$R.reg_after_close = Reg-Desktop 'HKCU\Control Panel\Desktop, after the close'
$R.after_close_path = Get-WallpaperPath
$R.close_restored = ($R.after_close_path -eq $R.baseline_path)
Beat "  after the close the path is the buyer's own again: $($R.close_restored)"
$R.backup_after_close = Backup-State 'after the close'
if (-not $R.closed_cleanly) { $R.close_verdict = 'UNVERIFIED: the app did not exit on a close request, so the restore path was not exercised' }
elseif ($R.close_restored) { $R.close_verdict = 'restored on a clean close' }
else { $R.close_verdict = 'NOT restored on a clean close' }
Beat "  close verdict: $($R.close_verdict)"

$R | ConvertTo-Json -Depth 8 | Set-Content -Path (Join-Path $OutDir 'wallpaper.json') -Encoding UTF8
Get-Process -Name javaw, java, wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Beat 'done'
exit 0

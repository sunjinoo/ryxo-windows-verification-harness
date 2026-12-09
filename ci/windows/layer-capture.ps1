<#
  What the desktop layer actually paints, on a package built from the fix head, in three parts.

  1. The layer started directly with its own capture switch:
       runtime\bin\javaw.exe -Dfile.encoding=UTF-8 -Ddsx.captureLayer=<out>\layer.png -cp "lib\*" com.dsx.ui.Main --desktop-layer
     The app snapshots its own layer scene to layer.png eight seconds after the layer window opens and says so in the
     log ("desktop layer: captured to ..."). The describe() dump it writes just above the "attached to" line, that
     line, the capture line and every "the theme background:" line are copied out verbatim.

  2. A desktop-only screenshot with the app's main window minimised, at the same moment, so layer.png can be compared
     with what is on the real desktop behind the icons.

  3. The plain Ryxo.cmd start, from a normal folder and from a folder with Arabic characters, on the same build: the
     launcher fix is that the start now uses javaw.exe with no folder named in the command, so it should show a
     window and start from either folder.
#>
param(
  [Parameter(Mandatory = $true)][string]$Root,
  [Parameter(Mandatory = $true)][string]$OutDir,
  [string]$ArabicRoot = '',
  [int]$LayerWaitSeconds = 90,
  [int]$StartWaitSeconds = 120
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$env:JAVA_TOOL_OPTIONS = '-Dprism.order=sw'
. (Join-Path $PSScriptRoot 'diag-lib.ps1')
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

Add-Type -ErrorAction SilentlyContinue -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class LW {
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern IntPtr FindWindow(string cls, string title);
}
"@

$R = [ordered]@{ root = $Root; arabic_root = $ArabicRoot }
$heart = Join-Path $OutDir 'heartbeat.txt'
function Beat([string]$m) { Say $m; Add-Content -Path $heart -Value ("[{0}] {1}" -f (Now), $m) }

$logDirs = @((Join-Path $env:APPDATA 'Ryxo\logs'))
function AppLogPath { Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log' }
function AppLines { $p = AppLogPath; if (Test-Path $p) { @(Get-Content $p) } else { @() } }
function LauncherLines {
  $p = Join-Path $env:APPDATA 'Ryxo\logs\launcher.log'
  if (Test-Path $p) { @(Get-Content $p) } else { @() }
}
function Clear-All {
  Get-Process -Name javaw, java, wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 3
  foreach ($f in @('ryxo.log', 'launcher.log')) { Remove-Item (Join-Path $env:APPDATA "Ryxo\logs\$f") -Force -ErrorAction SilentlyContinue }
}

# The main window is titled "Ryxo - <edition>"; the layer's own windows are titled "RYXO Desktop ..." and stay up.
function Hide-MainWindow {
  $n = 0
  foreach ($w in [DW]::Top()) {
    $f = $w.Split('|')
    $title = $f[1]
    if ($title -cmatch '^Ryxo ' -and $f[3] -eq 'vis=True') {
      $h = [IntPtr]([Convert]::ToInt64($f[0], 16))
      [LW]::ShowWindow($h, 6) | Out-Null
      $n++
      Say "minimised [$title]"
    }
  }
  return $n
}

function Restore-MainWindow {
  foreach ($w in [DW]::Top()) {
    $f = $w.Split('|')
    if ($f[1] -cmatch '^Ryxo ' -and $f[4] -eq 'min=True') {
      [LW]::ShowWindow([IntPtr]([Convert]::ToInt64($f[0], 16)), 9) | Out-Null
    }
  }
}

# A pixel comparison over the region above the taskbar, sampled every fourth pixel.
function Compare-Shots([string]$a, [string]$b, [string]$label) {
  $out = [ordered]@{ label = $label; a = $a; b = $b }
  try {
    Add-Type -AssemblyName System.Drawing
    $i1 = [System.Drawing.Bitmap]::FromFile($a)
    $i2 = [System.Drawing.Bitmap]::FromFile($b)
    $out.size_a = "$($i1.Width)x$($i1.Height)"
    $out.size_b = "$($i2.Width)x$($i2.Height)"
    $w = [math]::Min($i1.Width, $i2.Width)
    $h = [math]::Min($i1.Height, $i2.Height)
    $taskbarTop = [math]::Min($h, 675)
    $diffAbove = 0; $totalAbove = 0; $sumAbove = 0.0; $diffBar = 0; $totalBar = 0
    for ($y = 0; $y -lt $h; $y += 4) {
      for ($x = 0; $x -lt $w; $x += 4) {
        $c1 = $i1.GetPixel($x, $y); $c2 = $i2.GetPixel($x, $y)
        $d = [math]::Abs($c1.R - $c2.R) + [math]::Abs($c1.G - $c2.G) + [math]::Abs($c1.B - $c2.B)
        if ($y -lt $taskbarTop) { $totalAbove++; $sumAbove += $d / 3.0; if ($d -gt 24) { $diffAbove++ } }
        else { $totalBar++; if ($d -gt 24) { $diffBar++ } }
      }
    }
    $out.pixels_compared_above_taskbar = $totalAbove
    $out.pixels_differing_above_taskbar = $diffAbove
    $out.percent_differing_above_taskbar = if ($totalAbove -gt 0) { [math]::Round(100.0 * $diffAbove / $totalAbove, 2) } else { 0 }
    $out.mean_channel_difference_above_taskbar = if ($totalAbove -gt 0) { [math]::Round($sumAbove / $totalAbove, 2) } else { 0 }
    $out.pixels_differing_in_taskbar_band = $diffBar
    $out.pixels_compared_in_taskbar_band = $totalBar
    $i1.Dispose(); $i2.Dispose()
  } catch { $out.error = $_.ToString() }
  return [pscustomobject]$out
}


# The wallpaper the buyer has, read straight from the user's own settings, so the run can say whether the app changed
# it and whether the app handed it back.
function Read-Wallpaper {
  $k = 'HKCU:\Control Panel\Desktop'
  $v = Get-ItemProperty -Path $k -ErrorAction SilentlyContinue
  return [pscustomobject]@{
    WallPaper      = [string]$v.WallPaper
    WallpaperStyle = [string]$v.WallpaperStyle
    TileWallpaper  = [string]$v.TileWallpaper
  }
}
function Show-Wallpaper([string]$label, $w) {
  Beat ("   {0}: WallPaper=[{1}] WallpaperStyle=[{2}] TileWallpaper=[{3}]" -f $label, $w.WallPaper, $w.WallpaperStyle, $w.TileWallpaper)
}
Add-Type -ErrorAction SilentlyContinue -TypeDefinition @"
using System; using System.Runtime.InteropServices;
public static class WMC { [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string t);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l); }
"@

# ---------- 1 and 2: the layer with its own capture, and the desktop behind the icons ----------
Clear-All
Beat '0: the wallpaper settings before the app is started'
$R.wallpaper_before = Read-Wallpaper
Show-Wallpaper 'before' $R.wallpaper_before
$cap = Join-Path $OutDir 'layer.png'
Remove-Item $cap -Force -ErrorAction SilentlyContinue
$javaw = Join-Path $Root 'runtime\bin\javaw.exe'
$R.javaw_present = Test-Path $javaw
Beat "1: starting the layer directly from [$Root] with the capture switch; layer.png -> [$cap]"
$so = Join-Path $OutDir 'layer-stdout.txt'
$se = Join-Path $OutDir 'layer-stderr.txt'
$args1 = @('-Dfile.encoding=UTF-8', "-Ddsx.captureLayer=$cap", '-cp', '"lib\*"', 'com.dsx.ui.Main', '--desktop-layer')
Beat ("   command: runtime\bin\javaw.exe " + ($args1 -join ' '))
$p = Start-Process -FilePath $javaw -ArgumentList $args1 -WorkingDirectory $Root -PassThru -RedirectStandardOutput $so -RedirectStandardError $se
Beat "   pid $($p.Id)"

$t0 = Get-Date
$attached = $null; $captured = $null
while (((Get-Date) - $t0).TotalSeconds -lt $LayerWaitSeconds) {
  Start-Sleep -Seconds 3
  $lines = AppLines
  if (-not $attached) { $attached = @($lines | Where-Object { $_ -match 'desktop layer: attached to' }) | Select-Object -Last 1 }
  if (-not $captured) { $captured = @($lines | Where-Object { $_ -match 'desktop layer: captured to' }) | Select-Object -Last 1 }
  Beat ("   {0:N0} s: attached {1}; captured {2}; alive {3}" -f ((Get-Date) - $t0).TotalSeconds, $(if ($attached) { 'yes' } else { 'no' }), $(if ($captured) { 'yes' } else { 'no' }), (-not $p.HasExited))
  if ($captured) { break }
  if ($p.HasExited) { Beat "   the runtime exited with $($p.ExitCode)"; break }
}
Start-Sleep -Seconds 2

$R.layer_png = $cap
$R.layer_png_exists = Test-Path $cap
if ($R.layer_png_exists) { $R.layer_png_bytes = (Get-Item $cap).Length }

Beat '2: the desktop behind the icons, with the app main window minimised'
# The runner's own console window sits over the middle of the screen and was hiding about 89 per cent of the desktop.
# It is minimised for the shot and put back afterwards, so the picture shows the desktop rather than the job log.
$consoleHwnd = [IntPtr]::Zero
foreach ($w in [DW]::Top()) {
  $f = $w.Split('|')
  if ($f[2] -eq 'CASCADIA_HOSTING_WINDOW_CLASS') { $consoleHwnd = [IntPtr]([Convert]::ToInt64($f[0], 16)); Beat "   the runner console to move out of the way: $w"; break }
}
$R.console_moved = $false
if ($consoleHwnd -ne [IntPtr]::Zero) {
  $R.console_moved = [LW]::ShowWindow($consoleHwnd, 6)
  Beat "   runner console minimised for the shot: $($R.console_moved)"
  Start-Sleep -Seconds 2
} else {
  Beat '   no runner console window found; the shot may still be covered by it'
}
$full = Save-Screen $OutDir 'layer-run-full.png'
$minimised = Hide-MainWindow
Beat "   main windows minimised: $minimised"
Start-Sleep -Seconds 3
$desk = Save-Screen $OutDir 'layer-run-desktop.png'
if ($consoleHwnd -ne [IntPtr]::Zero) {
  [LW]::ShowWindow($consoleHwnd, 9) | Out-Null
  Beat '   runner console restored after the shot'
  Start-Sleep -Seconds 1
}
$R.main_windows_minimised = $minimised
$R.full_shot = $full
$R.desktop_shot = $desk
$rep = Get-WindowReport
$rep | Set-Content -Path (Join-Path $OutDir 'layer-run-windows.txt') -Encoding UTF8
$rep | ForEach-Object { Beat ('  ' + $_) }

if ($R.layer_png_exists) { $R.compare_layer_to_desktop = Compare-Shots $cap $desk 'layer.png against the desktop screenshot' ; Beat ("   layer.png vs desktop: {0}% of pixels differ above the taskbar (mean channel difference {1})" -f $R.compare_layer_to_desktop.percent_differing_above_taskbar, $R.compare_layer_to_desktop.mean_channel_difference_above_taskbar) }

Beat '2a: the wallpaper settings while the layer is on'
$R.wallpaper_after = Read-Wallpaper
Show-Wallpaper 'after' $R.wallpaper_after
$changed = ($R.wallpaper_after.WallPaper -ne $R.wallpaper_before.WallPaper)
$R.wallpaper_changed = $changed
Beat "   the wallpaper path changed while the layer was on: $changed"
$appOwned = ($R.wallpaper_after.WallPaper -match 'Ryxo|DesktopStudioX|dsx') -or ($R.wallpaper_after.WallPaper -match [regex]::Escape($env:APPDATA))
$R.wallpaper_after_is_app_owned = $appOwned
Beat "   the new path sits under the app's own folders: $appOwned"
$backup = Join-Path $env:APPDATA 'Ryxo\wallpaper-backup.txt'
$R.wallpaper_backup_path_exists = Test-Path $backup
if ($R.wallpaper_backup_path_exists) {
  $R.wallpaper_backup_contents = @(Get-Content $backup -ErrorAction SilentlyContinue)
  Beat "   %APPDATA%\Ryxo\wallpaper-backup.txt exists and holds:"
  $R.wallpaper_backup_contents | ForEach-Object { Beat ('     ' + $_) }
} else {
  Beat '   %APPDATA%\Ryxo\wallpaper-backup.txt does not exist'
}

Beat '2b: closing the app, then the wallpaper settings again'
# The main window is found the same way the minimise step finds it: by its title, from the window list, because
# FindWindow by class alone came back empty on this image and the close request never left the harness.
$hwnd = [IntPtr]::Zero
foreach ($w in [DW]::Top()) {
  $f = $w.Split('|')
  if ($f[1] -cmatch '^Ryxo - ') { $hwnd = [IntPtr]([Convert]::ToInt64($f[0], 16)); Beat "   main window to close: $w"; break }
}
$asked = $false
if ($hwnd -ne [IntPtr]::Zero) { $asked = [WMC]::PostMessage($hwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) }
Beat "   asked the main window to close (WM_CLOSE): $asked"
$t1 = Get-Date
while (((Get-Date) - $t1).TotalSeconds -lt 20 -and -not $p.HasExited) { Start-Sleep -Seconds 1 }
if (-not $p.HasExited) { Beat '   it did not exit on a close request; stopping it'; Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; $R.close_method = 'force stop' } else { $R.close_method = 'close request' }
Beat "   how the app was closed: $($R.close_method)"
Start-Sleep -Seconds 5
$R.wallpaper_restored = Read-Wallpaper
Show-Wallpaper 'after the close' $R.wallpaper_restored
$cameBack = ($R.wallpaper_restored.WallPaper -eq $R.wallpaper_before.WallPaper)
$R.wallpaper_came_back = $cameBack
Beat "   the buyer's own wallpaper came back: $cameBack"
# A wallpaper that never left cannot "come back": if it never changed, or if the app had to be force-stopped, the
# restore path has not been tested at all and the report has to say that rather than show a green tick.
if (-not $R.wallpaper_changed) {
  $R.wallpaper_restore_verdict = 'UNVERIFIED: the wallpaper never changed, so there was nothing to hand back'
} elseif ($R.close_method -eq 'force stop') {
  $R.wallpaper_restore_verdict = 'UNVERIFIED: the app was force-stopped, so a clean-exit restore was never exercised'
} elseif ($cameBack) {
  $R.wallpaper_restore_verdict = 'restored: the original path is back after a clean close'
} else {
  $R.wallpaper_restore_verdict = 'NOT restored: the wallpaper is still the app''s own after a clean close'
}
Beat "   restore verdict: $($R.wallpaper_restore_verdict)"
Save-Screen $OutDir 'layer-after-close.png' | Out-Null

# ---------- the log lines, verbatim ----------
$lines = AppLines
$idx = -1
for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match 'desktop layer: attached to') { $idx = $i } }
$block = @()
if ($idx -ge 0) {
  $from = [math]::Max(0, $idx - 30)
  $block += $lines[$from..$idx]
} else {
  $block += 'NO "desktop layer: attached to" LINE IN THE APP LOG'
}
$block += ''
$block += '--- every desktop layer, theme background, capture and error line ---'
$block += @($lines | Where-Object { $_ -match 'desktop layer|theme background|metrics sample failed|Exception|ERROR' })
$fullLog = Join-Path $OutDir 'app-log-full.txt'
$lines | Set-Content -Path $fullLog -Encoding UTF8
$R.app_log_full = $fullLog
$blockFile = Join-Path $OutDir 'layer-lines.txt'
$block | Set-Content -Path $blockFile -Encoding UTF8
$R.layer_lines_file = $blockFile
Beat '--- the log, verbatim ---'
$block | ForEach-Object { Beat ('  ' + $_) }
$R.attached_line = $attached
$R.placement_line = (@($lines | Where-Object { $_ -match 'desktop layer: placement' }) | Select-Object -Last 1)
$R.captured_line = $captured
Beat 'THE THREE LINES THIS RUN IS FOR:'
Beat ('  attached:  ' + $attached)
Beat ('  placement: ' + $R.placement_line)
Beat ('  captured:  ' + $captured)
$R.launcher_lines = LauncherLines

Restore-MainWindow
Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
Get-Process -Name javaw, java -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 3
$d = Close-Dialogs 'the plain start'

# ---------- 3: the plain Ryxo.cmd start, normal folder then Arabic folder ----------
function Try-PlainStart([string]$root, [string]$tag, [int]$seconds) {
  Clear-All
  $r = [ordered]@{ tag = $tag; root = $root }
  $cmd = Join-Path $root 'Ryxo.cmd'
  if (-not (Test-Path $cmd)) { $r.error = 'no Ryxo.cmd at that root'; return $r }
  Beat "${tag}: starting Ryxo.cmd from [$root]"
  $t0 = Get-Date
  Start-Process -FilePath $cmd -WorkingDirectory $root | Out-Null
  $w = $null
  while (((Get-Date) - $t0).TotalSeconds -lt $seconds) {
    Start-Sleep -Seconds 3
    $w = Get-RyxoWindow
    if ($w) { break }
  }
  $elapsed = [math]::Round(((Get-Date) - $t0).TotalSeconds)
  $r.seconds_to_window = $elapsed
  $r.window = $w
  $r.visible = if ($w) { ($w -match 'vis=True') } else { $false }
  if ($w) {
    $f = $w.Split('|')
    $rc = ($f[5] -replace '^rect=', '').Split(',') | ForEach-Object { [int]$_ }
    $r.rect = "$($rc[0]),$($rc[1]) $($rc[2] - $rc[0])x$($rc[3] - $rc[1])"
    $r.title = $f[1]
  }
  $r.shot = Save-Screen $OutDir "$tag.png"
  $r.windows = Get-WindowReport
  $r.windows | Set-Content -Path (Join-Path $OutDir "$tag-windows.txt") -Encoding UTF8
  $r.app_lines = @(AppLines | Where-Object { $_ -match 'starting on|window shown|desktop layer|theme background|Exception|ERROR' })
  $r.launcher = LauncherLines
  Beat ("   {0}: window {1} after {2} s; visible {3}; rect {4}" -f $tag, $(if ($w) { $w } else { 'NONE' }), $elapsed, $r.visible, $r.rect)
  Beat "   launcher.log:"; $r.launcher | ForEach-Object { Beat ('     ' + $_) }
  Beat "   app log lines of interest:"; $r.app_lines | ForEach-Object { Beat ('     ' + $_) }
  Restore-MainWindow
  Get-Process -Name javaw, java, wscript -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 2
  $null = Close-Dialogs "$tag done"
  return $r
}

$R.plain_start = Try-PlainStart $Root 'plain' $StartWaitSeconds
if ($ArabicRoot -and (Test-Path (Join-Path $ArabicRoot 'Ryxo.cmd'))) {
  $R.arabic_start = Try-PlainStart $ArabicRoot 'arabic' $StartWaitSeconds
} else {
  $R.arabic_start = [ordered]@{ error = "no Arabic tree at [$ArabicRoot]" }
  Beat "3: no Arabic tree at [$ArabicRoot]"
}

$R | ConvertTo-Json -Depth 8 | Set-Content -Path (Join-Path $OutDir 'layer-capture.json') -Encoding UTF8
Beat 'done'
exit 0

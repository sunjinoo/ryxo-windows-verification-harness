<#
The desktop layer on the runner's real desktop: what is on screen, what the Windows taskbar does while the app runs,
what happens to it when the app is closed properly and when it is killed hard, the notification area, the graphics
adapter, and how many monitors this session has. Every line is a reading: a window handle, a visibility flag, a
registry value, a log line or a screenshot that was inspected. Nothing here is inferred from a setting.
#>
param(
  [string]$Root = '',
  [string]$OutDir = (Join-Path $env:RUNNER_TEMP 'shots'),
  [switch]$Quiet
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Hb = Join-Path $OutDir 'heartbeat-desktop.txt'

function Beat([string]$m) {
  $line = '[' + (Get-Date -Format 'HH:mm:ss.fff') + '] ' + $m
  Add-Content -Path $Hb -Value $line
  Write-Host $line
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$code = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class DW {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int pid);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowW(string cls, string title);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, IntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

  private static List<string> items;
  private static bool Cb(IntPtr h, IntPtr l) {
    StringBuilder t = new StringBuilder(512); GetWindowTextW(h, t, 512);
    StringBuilder c = new StringBuilder(256); GetClassNameW(h, c, 256);
    int pid; GetWindowThreadProcessId(h, out pid);
    RECT r; GetWindowRect(h, out r);
    items.Add(h.ToInt64().ToString() + "|" + pid.ToString() + "|" + c.ToString() + "|" + t.ToString() + "|" + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom + "|" + (IsWindowVisible(h) ? "visible" : "hidden"));
    return true;
  }
  public static string[] List() {
    items = new List<string>();
    EnumWindows(new EnumProc(Cb), IntPtr.Zero);
    return items.ToArray();
  }
  public static string Probe(string cls) {
    IntPtr h = FindWindowW(cls, null);
    if (h == IntPtr.Zero) { return "absent"; }
    RECT r; GetWindowRect(h, out r);
    return "handle " + h.ToInt64().ToString() + ", " + (IsWindowVisible(h) ? "visible" : "hidden") + ", rect " + r.Left + "," + r.Top + "," + r.Right + "," + r.Bottom;
  }
  public static string Show(string cls) {
    IntPtr h = FindWindowW(cls, null);
    if (h == IntPtr.Zero) { return "absent"; }
    bool ok = ShowWindow(h, 5);
    return "shown=" + ok + ", now " + (IsWindowVisible(h) ? "visible" : "hidden");
  }
  public static bool Close(IntPtr h) { return PostMessageW(h, 0x0010, IntPtr.Zero, IntPtr.Zero); }
  public static void Click(int x, int y) { SetCursorPos(x, y); mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); mouse_event(0x0004, 0, 0, 0, IntPtr.Zero); }
}
'@
Add-Type -TypeDefinition $code -Language CSharp -ErrorAction SilentlyContinue

function Shot([string]$name) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap($b.Width, $b.Height)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size)
  $p = Join-Path $OutDir $name
  $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Beat ('  captured ' + $p)
}

function ShotAround([string]$name, [int]$w, [int]$h, [int]$cx, [int]$cy) {
  $x = $cx - [int]($w / 2)
  $y = $cy - [int]($h / 2)
  $bmp = New-Object System.Drawing.Bitmap($w, $h)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($x, $y, 0, 0, $bmp.Size)
  $p = Join-Path $OutDir $name
  $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Beat ('  captured ' + $w + 'x' + $h + ' around ' + $cx + ',' + $cy + ': ' + $p)
}

function ShotCorner([string]$name, [int]$w, [int]$h) {
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $x = $b.X + $b.Width - $w
  $y = $b.Y + $b.Height - $h
  $bmp = New-Object System.Drawing.Bitmap($w, $h)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($x, $y, 0, 0, $bmp.Size)
  $p = Join-Path $OutDir $name
  $bmp.Save($p, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Beat ('  captured the bottom-right ' + $w + 'x' + $h + ' corner at ' + $x + ',' + $y + ': ' + $p)
}

$appDir = Join-Path $env:LOCALAPPDATA 'Ryxo'
$lnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Ryxo.lnk'
$pidFile = Join-Path $env:APPDATA 'Ryxo\desktop-layer.pid'
$appLog = Join-Path $env:APPDATA 'Ryxo\logs\ryxo.log'

function App-Pids {
  return @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw' } | ForEach-Object { $_.Id })
}

function Read-Desk([string]$label) {
  Beat ('  ' + $label)
  Beat ('    Windows taskbar (Shell_TrayWnd): ' + [DW]::Probe('Shell_TrayWnd'))
  Beat ('    secondary taskbar (Shell_SecondaryTrayWnd): ' + [DW]::Probe('Shell_SecondaryTrayWnd'))
  Beat ('    notification area (TrayNotifyWnd): ' + [DW]::Probe('TrayNotifyWnd'))
  Beat ('    clock (TrayClockWClass): ' + [DW]::Probe('TrayClockWClass'))
  Beat ('    desktop listview (SysListView32 under Progman) is not probed by class name alone; Progman: ' + [DW]::Probe('Progman'))
  $pids = App-Pids
  Beat ('    java or javaw pids: ' + ($pids -join ', '))
  $all = @()
  try { $all = [DW]::List() } catch { Beat ('    the window list failed: ' + $_.Exception.Message) }
  Beat ('    windows on this desktop: ' + $all.Count + ', of them owned by the app:')
  $n = 0
  foreach ($r in $all) {
    $f = $r -split '\|'
    if ($pids -contains [int]$f[1]) {
      $n = $n + 1
      Beat ('      hwnd ' + $f[0] + ' pid ' + $f[1] + ' class [' + $f[2] + '] title [' + $f[3] + '] rect ' + $f[4] + ' ' + $f[5])
    }
  }
  if ($n -eq 0) { Beat '      none: no window on this desktop belongs to a java process' }
  Beat ('    the taskbar-class windows again, with their owning process:')
  foreach ($r in $all) {
    $f = $r -split '\|'
    if ($f[2] -match '^(Shell_TrayWnd|Shell_SecondaryTrayWnd|TrayNotifyWnd|TrayClockWClass|Progman|WorkerW|Shell_TrayWnd)$') {
      $nm = '?'
      try { $nm = (Get-Process -Id ([int]$f[1]) -ErrorAction SilentlyContinue).ProcessName } catch { }
      Beat ('      hwnd ' + $f[0] + ' ' + $nm + ' class [' + $f[2] + '] title [' + $f[3] + '] rect ' + $f[4] + ' ' + $f[5])
    }
  }
}

function Log-Grep([string]$label, [string]$pattern) {
  if (-not (Test-Path $appLog)) { Beat ('  ' + $label + ': no app log at ' + $appLog); return }
  $m = @(Get-Content $appLog -ErrorAction SilentlyContinue | Where-Object { $_ -match $pattern })
  Beat ('  ' + $label + ': ' + $m.Count + ' app log lines match /' + $pattern + '/, the last of them:')
  foreach ($l in @($m | Select-Object -Last 10)) { Beat ('    ' + $l) }
}

function Wait-Javaw([int]$seconds) {
  for ($i = 0; $i -lt [int]($seconds / 2); $i++) {
    $p = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw') -and $_.MainWindowHandle -ne 0 })
    if ($p.Count -gt 0) { return $p[0] }
    Start-Sleep -Seconds 2
  }
  return $null
}

Beat 'A0: this machine, read from it, before the desktop layer is looked at'
$k = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
Beat ('  registry ProductName: ' + $k.ProductName)
Beat ('  DisplayVersion: ' + $k.DisplayVersion + '; CurrentBuild: ' + $k.CurrentBuild + '; UBR: ' + $k.UBR + '; EditionID: ' + $k.EditionID + '; InstallationType: ' + $k.InstallationType)
Beat ('  session: this process session id ' + (Get-Process -Id $PID).SessionId + ', UserInteractive ' + [Environment]::UserInteractive)
$ex = @(Get-Process explorer -ErrorAction SilentlyContinue)
Beat ('  explorer.exe processes: ' + $ex.Count + ', session ids ' + (($ex | ForEach-Object { $_.SessionId }) -join ', '))
Beat ('  a real desktop, not a service session: Progman ' + [DW]::Probe('Progman') + '; Shell_TrayWnd ' + [DW]::Probe('Shell_TrayWnd') + '; TrayNotifyWnd ' + [DW]::Probe('TrayNotifyWnd'))
$os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
Beat ('  OS: ' + $os.Caption + ', version ' + $os.Version + ', build ' + $os.BuildNumber)
$cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
Beat ('  model: ' + $cs.Manufacturer + ' ' + $cs.Model)
Beat ('  the process running this is interactive: ' + [Environment]::UserInteractive)
$screens = @([System.Windows.Forms.Screen]::AllScreens)
Beat ('  monitors this session reports: ' + $screens.Count)
foreach ($s in $screens) { Beat ('    ' + $s.DeviceName + ' bounds ' + $s.Bounds.X + ',' + $s.Bounds.Y + ' ' + $s.Bounds.Width + 'x' + $s.Bounds.Height + ', primary ' + $s.Primary) }
$dm = @(Get-CimInstance Win32_DesktopMonitor -ErrorAction SilentlyContinue)
Beat ('  Win32_DesktopMonitor entries: ' + $dm.Count + $(if ($dm.Count -gt 0) { ' (' + (($dm | ForEach-Object { $_.Name + ' ' + $_.ScreenWidth + 'x' + $_.ScreenHeight }) -join ', ') + ')' } else { '' }))
$vc = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)
Beat ('  video controllers: ' + $vc.Count)
foreach ($v in $vc) { Beat ('    ' + $v.Name + ' | driver ' + $v.DriverVersion + ' | processor ' + $v.VideoProcessor + ' | adapter RAM ' + $v.AdapterRAM + ' | status ' + $v.Status) }
Beat ('  a real GPU present: ' + (($vc | Where-Object { $_.Name -notmatch 'Basic|Hyper-V|Remote|Standard' }).Count -gt 0))
Beat ('  install folder present: ' + (Test-Path $appDir) + '; shortcut present: ' + (Test-Path $lnk))

Beat 'A1: the app running, and what the desktop looks like with it'
if (-not (Test-Path $lnk)) {
  Beat '  no start menu shortcut: the app is not installed on this machine, so it is installed from the package first'
  if ($Root -and (Test-Path (Join-Path $Root 'Setup.cmd'))) {
    $io = Join-Path $OutDir 'desktop-install-output.txt'
    $ie = Join-Path $OutDir 'desktop-install-error.txt'
    $ip = Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + (Join-Path $Root 'Setup.cmd') + '" /install lite /quiet')) -RedirectStandardOutput $io -RedirectStandardError $ie -PassThru -NoNewWindow
    $idone = $ip.WaitForExit(300000)
    $icode = 'still running'
    if ($idone) { $icode = $ip.ExitCode }
    Beat ('  that install exited: ' + $idone + ', exit code ' + $icode)
    if (-not $idone) { & taskkill /T /F /PID $ip.Id 2>&1 | ForEach-Object { Beat ('    taskkill: ' + [string]$_) } }
    Beat ('  the shortcut is there now: ' + (Test-Path $lnk))
  } else {
    Beat ('  no package root was given, so the app cannot be installed here; nothing below can be measured')
    Beat 'done'
    exit 0
  }
}
if (-not (Test-Path $lnk)) { Beat '  still no start menu shortcut, so the desktop layer cannot be started'; Beat 'done'; exit 0 }
$lp = Start-Process -FilePath $lnk -PassThru
Beat ('  started the Start menu shortcut, pid ' + $lp.Id)
$win = Wait-Javaw 60
if ($win) { Beat ('  a java window: ' + $win.Id + '|' + $win.MainWindowTitle + '|' + $win.ProcessName) } else { Beat '  no java window within 60 s'; Beat 'done'; exit 0 }
Start-Sleep -Seconds 8
if (Test-Path $pidFile) { Beat ('  desktop-layer.pid: ' + ((Get-Content $pidFile) -join ' ')) }
Read-Desk 'A1: the desktop with the app running'
Log-Grep 'A1: what the app logged about the taskbar' 'taskbar|task bar'
$set = Join-Path $env:APPDATA 'Ryxo\settings-lite.json'
if (Test-Path $set) {
  Beat ('  the whole settings file the app is running with [' + $set + '], verbatim:')
  Get-Content $set | ForEach-Object { Beat ('    ' + $_) }
} else { Beat ('  no settings file at ' + $set) }
Log-Grep 'A1: every desktop layer line the app wrote' 'desktop layer|dock|surfaces|layer'
Shot 'desktop-layer-running.png'

Beat 'A2: the notification area, and the app own tray icon'
Read-Desk 'A2: the notification area windows'
Log-Grep 'A2: what the app logged about the tray icon' 'tray'
ShotCorner 'tray-corner.png' 420 90
Beat 'A2b: opening the overflow flyout, so an icon hidden there is either found or ruled out'
$sb = [System.Windows.Forms.SystemInformation]::VirtualScreen
$ox = $sb.X + $sb.Width - 210
$oy = $sb.Y + $sb.Height - 40
Beat ('  clicking the overflow chevron at ' + $ox + ',' + $oy)
try { [DW]::Click($ox, $oy) } catch { Beat ('  the click failed: ' + $_.Exception.Message) }
Start-Sleep -Seconds 4
Read-Desk 'A2b: the desktop with the overflow flyout opened'
Log-Grep 'A2b: any tray line the app wrote when the flyout opened' 'tray'
ShotCorner 'tray-overflow.png' 460 300
Shot 'tray-overflow-full.png'

  # The flyout hides an icon behind a chevron, so the only way to name what is in it is the tooltip Windows shows on
  # hover. The cursor is moved over each icon in turn, the tooltip windows are read by class and text, and a crop of the
  # screen around the cursor is kept, so the text and the picture are both evidence.
  Beat '  A2b: the flyout window itself, as Windows reports it'
  $fseen = 0
  foreach ($f in [DW]::List()) {
    $p = $f.Split('|')
    if ($p[5] -ne 'visible') { continue }
    if ($p[2] -match 'GlassWndClass|SunAwt|IME|MSCTF|Progman|WorkerW|Shell_TrayWnd') { continue }
    $r = $p[4].Split(',')
    if ([int]$r[2] -gt ($sb.Right - 460) -and [int]$r[1] -gt ($sb.Bottom - 280) -and [int]$r[3] -le $sb.Bottom) {
      Beat ('    ' + $f)
      $fseen = $fseen + 1
    }
  }
  Beat ('    windows in that corner other than ours and the shell: ' + $fseen)
  # The icons are inside the flyout window, and their centres were measured in the screenshot of it rather than
  # guessed from the taskbar: the flyout rect from Windows, plus 40, 77 and 116 across and 38 down, put the cursor
  # on the middle of each icon. The earlier offsets from the taskbar edge landed about 17 px left of every icon,
  # outside it, which is why three hovers produced no tooltip at all.
  $frect = $null
  foreach ($f in [DW]::List()) {
    $p = $f.Split('|')
    if ($p[2] -match 'TopLevelWindowForOverflowXamlIsland' -and $p[5] -eq 'visible') { $frect = $p[4]; break }
  }
  if ($frect) {
    $fr = $frect.Split(',')
    $hy = [int]$fr[1] + 38
    $hx = @(([int]$fr[0] + 40), ([int]$fr[0] + 77), ([int]$fr[0] + 116))
    Beat ('  the hover points come from the flyout rect ' + $frect + ', which puts them at ' + ($hx -join ',') + ' across and ' + $hy + ' down')
  } else {
    $hy = $sb.Bottom - 83
    $hx = @(($sb.Right - 267), ($sb.Right - 228), ($sb.Right - 188))
    Beat ('  no flyout rect was found, so the older offsets from the taskbar edge are used: ' + ($hx -join ',') + ' across and ' + $hy + ' down')
  }
  for ($i = 0; $i -lt $hx.Count; $i++) {
    # Windows shows a tooltip on a hover that moves, so the cursor is walked in and then nudged inside the icon before
    # the wait. Two captures are taken, because a tooltip that appears late is still a tooltip that appeared.
    [DW]::SetCursorPos(($hx[$i] - 14), ($hy - 6))
    Start-Sleep -Milliseconds 250
    [DW]::SetCursorPos($hx[$i], $hy)
    Start-Sleep -Milliseconds 250
    [DW]::SetCursorPos(($hx[$i] + 2), ($hy + 1))
    Start-Sleep -Milliseconds 900
    Beat ('  hovering at ' + $hx[$i] + ',' + $hy + ' (icon ' + ($i + 1) + ' of ' + $hx.Count + ')')
    ShotAround ('hover-' + ($i + 1) + 'a.png') 520 240 $hx[$i] $hy
    Start-Sleep -Milliseconds 1600
    $tips = @([DW]::List() | Where-Object { $_ -match '\|[^|]*[Tt]ooltip[^|]*\|' -and $_ -match '\|visible$' })
    Beat ('    visible tooltip windows after 2.7 s of hover: ' + $tips.Count)
    foreach ($t in $tips) { Beat ('      ' + $t) }
    $fly = @([DW]::List() | Where-Object { $_ -match '\|TopLevelWindowForOverflowXamlIsland\|' -and $_ -match '\|visible$' })
    foreach ($t in $fly) { Beat ('    the flyout window during the hover: ' + $t) }
    ShotAround ('hover-' + ($i + 1) + 'b.png') 520 240 $hx[$i] $hy
  }
  [DW]::Click($ox, $oy)
  Start-Sleep -Seconds 2
  Shot 'tray-overflow-closed.png'

Beat 'A3: our window frames on a real application window'
$np = $null
try { $np = Start-Process -FilePath 'notepad.exe' -PassThru } catch { Beat ('  notepad did not start: ' + $_.Exception.Message) }
if ($np) {
  $npw = $null
  for ($i = 0; $i -lt 15; $i++) {
    $npw = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -eq 'notepad' -and $_.MainWindowHandle -ne 0 })
    if ($npw.Count -gt 0) { break }
    Start-Sleep -Seconds 1
  }
  if ($npw.Count -gt 0) {
    Beat ('  notepad window: ' + $npw[0].Id + '|' + $npw[0].MainWindowTitle)
    Start-Sleep -Seconds 6
    Read-Desk 'A3: the desktop with a real application window open'
    Log-Grep 'A3: what the app logged about window chrome' 'chrome|frame|notepad'
    $all3 = @()
    try { $all3 = [DW]::List() } catch { }
    $npr = $null
    foreach ($r in $all3) {
      $f = $r -split '\|'
      if ([int]$f[1] -eq $npw[0].Id -and $f[3] -match 'Notepad') { $npr = $f; break }
    }
    if ($npr) {
      Beat ('  the notepad window itself: hwnd ' + $npr[0] + ' class [' + $npr[2] + '] rect ' + $npr[4])
      $pr = $npr[4] -split ','
      $nl = [int]$pr[0]; $nt = [int]$pr[1]; $nr = [int]$pr[2]; $nb = [int]$pr[3]
      $pids3 = App-Pids
      $over = 0
      foreach ($r in $all3) {
        $f = $r -split '\|'
        if (($pids3 -contains [int]$f[1]) -and $f[5] -eq 'visible') {
          $q = $f[4] -split ','
          $ol = [int]$q[0]; $ot = [int]$q[1]; $orr = [int]$q[2]; $ob = [int]$q[3]
          if (($ol -lt $nr) -and ($orr -gt $nl) -and ($ot -lt $nb) -and ($ob -gt $nt)) {
            $over = $over + 1
            Beat ('    one of ours overlaps it: hwnd ' + $f[0] + ' class [' + $f[2] + '] title [' + $f[3] + '] rect ' + $f[4])
          }
        }
      }
      Beat ('  visible windows of ours overlapping the notepad window: ' + $over)
      if ($npr[2] -match 'Notepad') { Beat '  the notepad window class is still the plain Windows one, [Notepad]' }
    } else { Beat '  the notepad window was not found in the window list' }
    Shot 'window-chrome.png'
  } else { Beat '  notepad opened no window within 15 s' }
  try { $np | Stop-Process -Force -ErrorAction SilentlyContinue } catch { }
} else { Beat '  no real application window to put frames on' }

Beat 'A3b: what the app own Desktop and Window chrome pages offer'
$dashp = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw') -and $_.MainWindowTitle -match 'Ryxo' })
if ($dashp.Count -gt 0) {
  $allw = @()
  try { $allw = [DW]::List() } catch { }
  $dr = $null
  foreach ($r in $allw) {
    $f = $r -split '\|'
    if ([int]$f[1] -eq $dashp[0].Id -and $f[3] -match 'Ryxo') { $dr = $f[4]; break }
  }
  if ($dr) {
    $dp = $dr -split ','
    foreach ($item in @(@('Desktop', 332), @('Window chrome', 370))) {
      $cx = [int]$dp[0] + 72
      $cy = [int]$dp[1] + [int]$item[1]
      Beat ('  clicking the ' + $item[0] + ' item at ' + $cx + ',' + $cy)
      try { [DW]::Click($cx, $cy) } catch { Beat ('    the click failed: ' + $_.Exception.Message) }
      Start-Sleep -Seconds 3
      Log-Grep ('  what the app logged for ' + $item[0]) 'desktop|chrome|taskbar|dock|frame'
      Shot ('page-' + ($item[0] -replace ' ', '-') + '.png')
    }
  } else { Beat '  the dashboard window rect could not be found' }
} else { Beat '  no dashboard window to click in' }

Beat 'A4: our Start menu'
$set = Join-Path $env:APPDATA 'Ryxo\settings-lite.json'
if (Test-Path $set) {
  Beat ('  the settings the app is running with [' + $set + '], the keys that name a menu, a hotkey or the taskbar:')
  try {
    $j = Get-Content $set -Raw | ConvertFrom-Json
    $hit = 0
    foreach ($pr in $j.PSObject.Properties) {
      if ($pr.Name -match 'menu|start|hotkey|key|taskbar|dock|tray|chrome') { Beat ('    ' + $pr.Name + ' = ' + [string]$pr.Value); $hit = $hit + 1 }
    }
    if ($hit -eq 0) { Beat '    none: the settings file names no menu, hotkey, dock or taskbar key' }
  } catch { Beat ('    the settings file could not be read as JSON: ' + $_.Exception.Message) }
} else { Beat ('  no settings file at ' + $set) }
$dash = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { ($_.ProcessName -eq 'java' -or $_.ProcessName -eq 'javaw') -and $_.MainWindowTitle -match 'Ryxo' })
if ($dash.Count -gt 0) {
  Beat ('  the dashboard window: ' + $dash[0].Id + '|' + $dash[0].MainWindowTitle + '; the Start X item in its sidebar is clicked, at the offset it was seen at in the screenshot')
  $all = @([DW]::List())
  $rect = $null
  foreach ($r in $all) {
    $f = $r -split '\|'
    if ([int]$f[1] -eq $dash[0].Id -and $f[3] -match 'Ryxo') { $rect = $f[4]; break }
  }
  if ($rect) {
    $p = $rect -split ','
    $x = [int]$p[0] + 72
    $y = [int]$p[1] + 543
    Beat ('    dashboard rect ' + $rect + ', clicking at ' + $x + ',' + $y)
    try { [DW]::Click($x, $y) } catch { Beat ('    the click failed: ' + $_.Exception.Message) }
    Start-Sleep -Seconds 4
    Read-Desk 'A4: the desktop after the click'
    Log-Grep 'A4: what the app logged about its Start menu' 'start menu|startmenu|start x|launcher'
    Shot 'start-menu.png'
  } else { Beat '    the dashboard window rect could not be found' }
} else { Beat '  no dashboard window to click in' }

Beat 'A5: closing the app properly, and whether the Windows taskbar comes back'
Read-Desk 'A5: the desktop just before the app is closed'
$all = @([DW]::List())
$closed = 0
foreach ($r in $all) {
  $f = $r -split '\|'
  if ((App-Pids) -contains [int]$f[1]) {
    $ok = $false
    try { $ok = [DW]::Close([IntPtr][int64]$f[0]) } catch { }
    if ($ok) { $closed = $closed + 1 }
  }
}
Beat ('  WM_CLOSE sent to ' + $closed + ' app windows')
$gone = $false
for ($i = 0; $i -lt 20; $i++) {
  if ((App-Pids).Count -eq 0) { $gone = $true; break }
  Start-Sleep -Seconds 2
}
Beat ('  the app processes are all gone: ' + $gone)
Read-Desk 'A5: the desktop after the app closed'
Shot 'after-clean-exit.png'

Beat 'A6: killing the java process hard, and whether the Windows taskbar comes back'
$lp2 = Start-Process -FilePath $lnk -PassThru
Beat ('  started the app again, pid ' + $lp2.Id)
$win2 = Wait-Javaw 60
if ($win2) { Beat ('  a java window: ' + $win2.Id + '|' + $win2.MainWindowTitle + '|' + $win2.ProcessName) } else { Beat '  no java window within 60 s'; Beat 'done'; exit 0 }
Start-Sleep -Seconds 8
Read-Desk 'A6: the desktop with the app running again, before the kill'
Shot 'before-forced-kill.png'
$killPids = App-Pids
Beat ('  taskkill /f on: ' + ($killPids -join ', '))
foreach ($kp in $killPids) {
  $o = & taskkill /f /pid $kp 2>&1
  foreach ($l in @($o)) { Beat ('    taskkill: ' + [string]$l) }
}
$came = -1
for ($i = 0; $i -lt 30; $i++) {
  Start-Sleep -Seconds 1
  $probe = [DW]::Probe('Shell_TrayWnd')
  if ($probe -match 'visible') { $came = $i + 1; break }
}
if ($came -ge 0) { Beat ('  the Windows taskbar was visible again ' + $came + ' s after the kill') } else { Beat '  the Windows taskbar was still hidden 30 s after the kill' }
Read-Desk 'A6: the desktop after the forced kill'
Shot 'after-forced-kill.png'
if ($came -lt 0) {
  Beat ('  the harness now shows the Windows taskbar itself, so the steps after this one are not measured on a hidden taskbar: ' + [DW]::Show('Shell_TrayWnd'))
  Start-Sleep -Seconds 2
  Read-Desk 'A6: the desktop after the harness showed the taskbar again'
}
Beat 'A7: the graphics reading the app itself wrote'
Log-Grep 'A7: pipeline, GPU or software rendering lines' 'pipeline|d3d|software|GPU|nvidia|prism'
Beat 'done'
exit 0
